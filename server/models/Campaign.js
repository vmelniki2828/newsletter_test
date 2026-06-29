const mongoose = require('mongoose');

const recipientSchema = new mongoose.Schema({
  contactId: { type: mongoose.Schema.Types.ObjectId, ref: 'Contact' },
  name: String,
  phone: String,
  status: { type: String, enum: ['pending', 'sent', 'failed'], default: 'pending' },
  sentAt: Date,
}, { _id: false });

const campaignSchema = new mongoose.Schema({
  owner: { type: mongoose.Schema.Types.ObjectId, ref: 'User', required: true },
  title: { type: String, required: true },
  message: { type: String, required: true },
  recipients: [recipientSchema],
  status: { type: String, enum: ['draft', 'sending', 'done'], default: 'draft' },
  sentAt: Date,
}, { timestamps: true });

module.exports = mongoose.model('Campaign', campaignSchema);
