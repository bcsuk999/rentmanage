'use strict';

const mongoose = require('mongoose');

const MEMBER_STATUSES = ['active', 'inactive'];
const KYC_STATUSES = ['pending_documents', 'complete', 'verified', 'rejected'];

const imageSchema = new mongoose.Schema(
  {
    bucket: { type: String, trim: true },
    path: { type: String, trim: true }, // Supabase Storage object path (source of truth)
    mimeType: { type: String, trim: true },
    sizeBytes: { type: Number, min: 0 },
    width: { type: Number, min: 0 },
    height: { type: Number, min: 0 },
    uploadedAt: { type: Date },
  },
  { _id: false }
);

const memberSchema = new mongoose.Schema(
  {
    // Owning landlord account (copied from the room). Scopes every query.
    ownerId: {
      type: mongoose.Schema.Types.ObjectId,
      required: true,
      index: true,
    },
    roomId: {
      type: mongoose.Schema.Types.ObjectId,
      ref: 'Room',
      required: true,
    },
    name: { type: String, required: [true, 'Name is required'], trim: true, maxlength: 120 },
    mobile: {
      type: String,
      required: [true, 'Mobile number is required'],
      trim: true,
      match: [/^[0-9]{10}$/, 'Mobile number must be 10 digits'],
    },
    aadhaarNumber: { type: String, trim: true, maxlength: 14 },
    parentName: { type: String, trim: true, maxlength: 120 },
    parentMobile: { type: String, trim: true, maxlength: 10 },
    address: { type: String, trim: true, maxlength: 500 },
    emergencyContact: { type: String, trim: true, maxlength: 120 },
    monthlyRent: {
      type: Number,
      required: [true, 'Monthly rent is required'],
      min: [1, 'Monthly rent must be greater than 0'],
    },
    rentStartDate: {
      type: Date,
      required: [true, 'Rent start date is required'],
    },
    joiningDate: { type: Date, required: true, default: Date.now },
    vacatingDate: { type: Date },
    status: { type: String, enum: MEMBER_STATUSES, default: 'active' },
    notes: { type: String, trim: true, maxlength: 1000 },
    // Optional profile photo; can be added/removed anytime.
    avatar: imageSchema,
    // Aadhaar images are sensitive (private bucket). Both required for KYC-complete.
    aadhaarFront: imageSchema,
    aadhaarBack: imageSchema,
    kycStatus: { type: String, enum: KYC_STATUSES, default: 'pending_documents' },
    documentsNote: { type: String, trim: true, maxlength: 300 },
  },
  // createdAt/updatedAt come from `timestamps` below.
  { timestamps: true }
);

// Compound indexes only: every single-field lookup below is a prefix of one of
// these, so keeping both would just add write cost. No text index: search runs
// on regex, and a text index would be write overhead for nothing.
memberSchema.index({ ownerId: 1, roomId: 1, status: 1, rentStartDate: 1 }); // room rollup + capacity count
memberSchema.index({ ownerId: 1, status: 1, rentStartDate: 1 }); // period generation for active members
memberSchema.index({ ownerId: 1, name: 1 }); // name-sorted lists
memberSchema.index({ ownerId: 1, mobile: 1 }); // exact/dup checks and search
memberSchema.index({ ownerId: 1, aadhaarNumber: 1 });

module.exports = mongoose.model('Member', memberSchema);
module.exports.MEMBER_STATUSES = MEMBER_STATUSES;
module.exports.KYC_STATUSES = KYC_STATUSES;
