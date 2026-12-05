import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { formatReportSms, sendSms } from '../_shared/sms.ts';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

Deno.serve(async (request) => {
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const authorization = request.headers.get('Authorization');
  const url = Deno.env.get('SUPABASE_URL');
  const anonKey = Deno.env.get('SUPABASE_ANON_KEY');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!authorization || !url || !anonKey || !serviceKey) {
    return json({ error: 'Authentication or server configuration is missing' }, 401);
  }

  const userClient = createClient(url, anonKey, {
    global: { headers: { Authorization: authorization } },
  });
  const token = authorization.replace(/^Bearer\s+/i, '');
  const { data: authData, error: authError } = await userClient.auth.getUser(token);
  if (authError || !authData.user) return json({ error: 'Authentication failed' }, 401);
  const { data: profile, error: profileError } = await userClient
    .from('users')
    .select('role')
    .eq('id', authData.user.id)
    .single();
  if (profileError || profile.role !== 'admin') {
    return json({ error: 'Administrator access required' }, 403);
  }

  const adminClient = createClient(url, serviceKey);
  const { data: reports, error: reportsError } = await adminClient
    .from('reports')
    .select('*')
    .in('sms_status', ['failed', 'pending'])
    .lt('sms_attempts', 3)
    .order('created_at')
    .limit(20);
  if (reportsError) return json({ error: reportsError.message }, 500);

  let retriedCount = 0;
  for (const report of reports) {
    const { data: department, error: departmentError } = await adminClient
      .from('departments')
      .select('code')
      .eq('id', report.department_id)
      .single();
    if (departmentError) return json({ error: departmentError.message }, 500);
    const { data: contacts, error: contactsError } = await adminClient
      .from('maintenance_contacts')
      .select('phone,categories')
      .eq('department_id', report.department_id)
      .eq('active', true);
    if (contactsError) return json({ error: contactsError.message }, 500);

    const matching = contacts.filter((contact) =>
      !contact.categories?.length || contact.categories.includes(report.category)
    );
    const targets = matching.length > 0 ? matching : contacts;
    const message = formatReportSms({
      departmentCode: department.code,
      roomNo: report.room_no,
      category: report.category,
      description: report.description,
      refNo: report.ref_no,
    });
    let anySuccess = false;
    let lastError = 'No active contact had a phone number.';
    for (const contact of targets) {
      if (!contact.phone) continue;
      const result = await sendSms(contact.phone, message);
      if (result.success) anySuccess = true;
      else lastError = result.error ?? 'SMS delivery failed.';
    }

    const { error: updateError } = await adminClient.from('reports').update({
      sms_status: anySuccess ? 'sent' : 'failed',
      sms_attempts: report.sms_attempts + 1,
      last_sms_error: anySuccess ? null : lastError,
      updated_at: new Date().toISOString(),
    }).eq('id', report.id);
    if (updateError) return json({ error: updateError.message }, 500);
    retriedCount++;
  }

  return json({ retriedCount });
});
