const twilio = require('twilio');

const USE_MOCK = !process.env.TWILIO_ACCOUNT_SID || process.env.TWILIO_ACCOUNT_SID === 'your_account_sid';

const sendSms = async (phone, message) => {
  if (USE_MOCK) {
    await new Promise(r => setTimeout(r, 200));
    if (Math.random() < 0.1) throw new Error('SMS delivery failed (mock)');
    console.log(`[SMS MOCK] To: ${phone} | "${message.substring(0, 50)}"`);
    return { sid: `MOCK_${Date.now()}`, status: 'sent' };
  }
  const client = twilio(process.env.TWILIO_ACCOUNT_SID, process.env.TWILIO_AUTH_TOKEN);
  const result = await client.messages.create({
    body: message, from: process.env.TWILIO_PHONE_NUMBER, to: phone,
  });
  console.log(`[SMS TWILIO] To: ${phone} | SID: ${result.sid} | Status: ${result.status}`);
  return { sid: result.sid, status: result.status };
};

module.exports = { sendSms };
