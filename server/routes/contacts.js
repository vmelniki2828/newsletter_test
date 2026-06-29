const router = require('express').Router();
const Contact = require('../models/Contact');
const auth = require('../middleware/auth');

router.use(auth);

router.get('/', async (req, res) => {
  try {
    const contacts = await Contact.find({ owner: req.userId }).sort({ createdAt: -1 });
    res.json(contacts);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.post('/', async (req, res) => {
  try {
    const { name, phone, group } = req.body;
    if (!name || !phone) return res.status(400).json({ message: 'Имя и телефон обязательны' });
    const contact = await Contact.create({ owner: req.userId, name, phone, group });
    res.status(201).json(contact);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.put('/:id', async (req, res) => {
  try {
    const contact = await Contact.findOneAndUpdate(
      { _id: req.params.id, owner: req.userId }, req.body, { new: true }
    );
    if (!contact) return res.status(404).json({ message: 'Контакт не найден' });
    res.json(contact);
  } catch (e) { res.status(500).json({ message: e.message }); }
});

router.delete('/:id', async (req, res) => {
  try {
    const contact = await Contact.findOneAndDelete({ _id: req.params.id, owner: req.userId });
    if (!contact) return res.status(404).json({ message: 'Контакт не найден' });
    res.json({ message: 'Удалено' });
  } catch (e) { res.status(500).json({ message: e.message }); }
});

module.exports = router;
