import { createClient } from 'https://esm.sh/@supabase/supabase-js@2';
import { formatReportSms, sendSms } from '../_shared/sms.ts';

const json = (body: unknown, status = 200) =>
  new Response(JSON.stringify(body), {
    status,
    headers: { 'Content-Type': 'application/json' },
  });

Deno.serve(async (request) => {
  if (request.method !== 'POST') return json({ error: 'Method not allowed' }, 405);
  const expectedSecret = Deno.env.get('SUPABASE_WEBHOOK_SECRET');
  if (!expectedSecret || request.headers.get('x-webhook-secret') !== expectedSecret) {
    return json({ error: 'Unauthorized webhook' }, 401);
  }

  const payload = await request.json();
  if (payload.type !== 'INSERT' || payload.table !== 'reports' || !payload.record?.id) {
    return json({ error: 'Expected a report INSERT webhook' }, 400);
  }

  const url = Deno.env.get('SUPABASE_URL');
  const serviceKey = Deno.env.get('SUPABASE_SERVICE_ROLE_KEY');
  if (!url || !serviceKey) return json({ error: 'Supabase server configuration is incomplete' }, 500);
  const supabase = createClient(url, serviceKey);
  const report = payload.record;
  const { data: department, error: departmentError } = await supabase
    .from('departments')
    .select('code')
    .eq('id', report.department_id)
    .single();
  if (departmentError) return json({ error: departmentError.message }, 500);

  const { data: contacts, error: contactsError } = await supabase
    .from('maintenance_contacts')
    .select('phone,categories')
    .eq('department_id', report.department_id)
    .eq('active', true);
  if (contactsError) return json({ error: contactsError.message }, 500);

  const matching = contacts.filter((contact) =>
    !contact.categories?.length || contact.categories.includes(report.category)
  );
  const targets = matching.length > 0 ? matching : contacts;
  if (targets.length === 0) {
    const { error } = await supabase.from('reports').update({
      sms_status: 'failed',
      sms_attempts: report.sms_attempts + 1,
      last_sms_error: 'No active maintenance contacts found.',
      updated_at: new Date().toISOString(),
    }).eq('id', report.id);
    if (error) return json({ error: error.message }, 500);
    return json({ sent: 0 });
  }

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

  const { error } = await supabase.from('reports').update({
    sms_status: anySuccess ? 'sent' : 'failed',
    sms_attempts: report.sms_attempts + 1,
    last_sms_error: anySuccess ? null : lastError,
    updated_at: new Date().toISOString(),
  }).eq('id', report.id);
  if (error) return json({ error: error.message }, 500);
  return json({ sent: anySuccess ? targets.length : 0 });
});
