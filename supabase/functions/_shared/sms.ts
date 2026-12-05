export type SmsResult = { success: boolean; error?: string };

export function formatReportSms(report: {
  departmentCode: string;
  roomNo: string;
  category: string;
  description: string;
  refNo: string;
}): string {
  const prefix = `DIU Report: ${report.departmentCode} Room ${report.roomNo} - ${report.category}. `;
  const suffix = ` Ref: ${report.refNo}`;
  const availableLength = 160 - prefix.length - suffix.length;
  const description = report.description.replace(/[\r\n]+/g, ' ').trim();
  const shortened = description.length > availableLength
    ? `${description.substring(0, Math.max(0, availableLength - 3))}...`
    : description;
  return `${prefix}${shortened}.${suffix}`;
}

export async function sendSms(phone: string, message: string): Promise<SmsResult> {
  const provider = Deno.env.get('SMS_GATEWAY_PROVIDER')?.toLowerCase();
  const apiKey = Deno.env.get('SMS_API_KEY');
  if (!apiKey) throw new Error('SMS_API_KEY is not configured in Supabase secrets.');

  const controller = new AbortController();
  const timeout = setTimeout(() => controller.abort(), 10_000);
  try {
    let response: Response;
    let body: Record<string, unknown>;

    switch (provider) {
      case 'ssl_wireless':
        response = await fetch(
          `${Deno.env.get('SMS_DOMAIN') ?? 'https://smsplus.sslwireless.com'}/api/v3/send-sms`,
          {
            method: 'POST',
            headers: { 'Content-Type': 'application/json' },
            body: JSON.stringify({
              api_token: apiKey,
              sid: Deno.env.get('SMS_SID') ?? '',
              msisdn: phone.startsWith('88') ? phone : `88${phone}`,
              sms: message,
              csms_id: `ref_${crypto.randomUUID()}`,
            }),
            signal: controller.signal,
          },
        );
        body = await response.json();
        return {
          success: response.ok &&
            (body.status === 'SUCCESS' || body.status_code === 200),
          error: response.ok ? String(body.error_message ?? 'SMS provider rejected the message.') : `HTTP ${response.status}`,
        };
      case 'bulksmsbd':
        response = await fetch('https://bulksmsbd.net/api/smsapi', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({
            api_key: apiKey,
            type: 'text',
            number: phone,
            senderid: Deno.env.get('SMS_SENDER_ID') ?? '',
            message,
          }),
          signal: controller.signal,
        });
        body = await response.json();
        return {
          success: response.ok && body.response_code === 202,
          error: response.ok ? String(body.error_message ?? 'SMS provider rejected the message.') : `HTTP ${response.status}`,
        };
      case 'alpha_sms':
        response = await fetch('https://api.sms.net.bd/sendsms', {
          method: 'POST',
          headers: { 'Content-Type': 'application/json' },
          body: JSON.stringify({ api_key: apiKey, msg: message, to: phone }),
          signal: controller.signal,
        });
        body = await response.json();
        return {
          success: response.ok && body.error === 0,
          error: response.ok ? String(body.msg ?? 'SMS provider rejected the message.') : `HTTP ${response.status}`,
        };
      default:
        throw new Error('Set SMS_GATEWAY_PROVIDER to a configured SMS provider.');
    }
  } finally {
    clearTimeout(timeout);
  }
}
