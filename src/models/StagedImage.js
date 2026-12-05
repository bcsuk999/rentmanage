'use strict';

const mongoose = require('mongoose');

const STAGED_IMAGE_KINDS = ['avatar', 'aadhaar_front', 'aadhaar_back'];

/**
 * An image uploaded before its member exists. The member form uploads each
 * image here first, then passes the ids to create-member, which moves the
 * object into the member's folder and deletes the staging record.
 *
 * The TTL only removes the record; abandoned objects are handled separately.
 */
const stagedImageSchema = new mongoose.Schema(
  {
    ownerId: {
      type: mongoose.Schema.Types.ObjectId,
      required: true,
      index: true,
    },
    kind: { type: String, enum: STAGED_IMAGE_KINDS, required: true },
    bucket: { type: String, trim: true },
    path: { type: String, trim: true, required: true },
    mimeType: { type: String, trim: true },
    sizeBytes: { type: Number, min: 0 },
    width: { type: Number, min: 0 },
    height: { type: Number, min: 0 },
    createdAt: { type: Date, default: Date.now, expires: '2h' },
  },
  { timestamps: false }
);

module.exports = mongoose.model('StagedImage', stagedImageSchema);
module.exports.STAGED_IMAGE_KINDS = STAGED_IMAGE_KINDS;
