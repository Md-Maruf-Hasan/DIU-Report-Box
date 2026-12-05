-- Create a private bucket named app-files in the Supabase Dashboard first:
-- max file size 10 MiB; allowed MIME types image/jpeg, image/png, image/webp,
-- application/pdf. No public bucket access is required.

drop policy if exists "firebase_users_upload_to_own_storage_folder"
  on storage.objects;
drop policy if exists "app_files_authenticated_read"
  on storage.objects;
drop policy if exists "app_files_authenticated_upload"
  on storage.objects;

create policy "app_files_authenticated_read"
  on storage.objects for select to authenticated
  using (bucket_id = 'app-files');

create policy "app_files_authenticated_upload"
  on storage.objects for insert to authenticated
  with check (
    bucket_id = 'app-files'
    and (metadata ->> 'size')::bigint <= 10485760
    and lower(coalesce(metadata ->> 'mimetype', '')) in (
      'image/jpeg', 'image/png', 'image/webp', 'application/pdf'
    )
    and (
      (
        (storage.foldername(name))[1] = (select auth.uid())::text
        and (storage.foldername(name))[2] in ('lostFound', 'reports', 'resources')
      )
      or (
        (storage.foldername(name))[1] = 'qa'
        and (storage.foldername(name))[2] ~ '^[0-9a-fA-F-]{36}$'
      )
    )
  );
