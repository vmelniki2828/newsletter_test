const mongoose = require('mongoose');

const contactSchema = new mongoose.Schema({
  owner: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  name: { type: String, required: true, trim: true },
  phone: { type: String, required: true, trim: true },
  group: { type: String, default: 'Без группы' },
}, { timestamps: true });

module.exports = mongoose.model('Contact', contactSchema);
