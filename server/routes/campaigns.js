const router = require('express').Router();
const Campaign = require('../models/Campaign');
const Contact = require('../models/Contact');
const auth = require('../middleware/auth');
const { sendSms } = require('../services/smsService');

router.use(auth);

router.get('/', async (req, res) => {
  try {
    const campaigns = await Campaign.find({ owner: req.userId }).sort({ createdAt: -1 });
    res.json(campaigns);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.post('/', async (req, res) => {
  try {
    const { title, message, contactIds } = req.body;
    if (!title || !message || !contactIds?.length) {
      return res.status(400).json({ message: 'Название, сообщение и контакты обязательны' });
    }
    const contacts = await Contact.find({ _id: { $in: contactIds }, owner: req.userId });
    const recipients = contacts.map(c => ({ contactId: c._id, name: c.name, phone: c.phone }));
    const campaign = await Campaign.create({ owner: req.userId, title, message, recipients });
    res.status(201).json(campaign);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.post('/:id/send', async (req, res) => {
  try {
    const campaign = await Campaign.findOne({ _id: req.params.id, owner: req.userId });
    if (!campaign) return res.status(404).json({ message: 'Рассылка не найдена' });
    if (campaign.status === 'done') return res.status(400).json({ message: 'Рассылка уже отправлена' });
    campaign.status = 'sending';
    await campaign.save();
    await Promise.allSettled(
      campaign.recipients.map(async (r, i) => {
        try {
          await sendSms(r.phone, campaign.message);
          campaign.recipients[i].status = 'sent';
          campaign.recipients[i].sentAt = new Date();
        } catch { campaign.recipients[i].status = 'failed'; }
      })
    );
    campaign.status = 'done';
    campaign.sentAt = new Date();
    campaign.markModified('recipients');
    await campaign.save();
    res.json(campaign);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.delete('/:id', async (req, res) => {
  try {
    const campaign = await Campaign.findOneAndDelete({ _id: req.params.id, owner: req.userId });
    if (!campaign) return res.status(404).json({ message: 'Рассылка не найдена' });
    res.json({ message: 'Удалено' });
  } catch (e) { res.status(500).json({ message: e.message }); }
});

module.exports = router;
