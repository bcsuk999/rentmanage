'use strict';

const crypto = require('crypto');
const { createClient } = require('@supabase/supabase-js');
const sharp = require('sharp');
const { ValidationError } = require('../utils/validate');

const BUCKET = process.env.SUPABASE_BUCKET_MEMBER_DOCS || 'member-docs';
const SIGNED_URL_TTL = Number(process.env.SUPABASE_SIGNED_URL_TTL_SECONDS || 3600);

const KINDS = {
  avatar: {
    field: 'avatar',
    label: 'Avatar photo',
    folder: 'avatar',
    maxWidth: 512,
    maxHeight: 512,
    fit: 'cover',
    quality: 72,
    maxBytes: 300 * 1024,
  },
  aadhaar_front: {
    field: 'aadhaarFront',
    label: 'Aadhaar front photo',
    folder: 'aadhaar/front',
    maxWidth: 1600,
    maxHeight: 1600,
    fit: 'inside',
    quality: 78,
    maxBytes: 900 * 1024,
  },
  aadhaar_back: {
    field: 'aadhaarBack',
    label: 'Aadhaar back photo',
    folder: 'aadhaar/back',
    maxWidth: 1600,
    maxHeight: 1600,
    fit: 'inside',
    quality: 78,
    maxBytes: 900 * 1024,
  },
};

const ALLOWED_MIME = new Set([
  'image/jpeg',
  'image/jpg',
  'image/png',
  'image/webp',
  'image/heic',
  'image/heif',
  // Some multipart clients (including Dart's http package) omit the part's
  // Content-Type, so multer reports the generic binary type. `sharp` still
  // decodes and rejects anything that is not a real image.
  'application/octet-stream',
]);

let client;

function isConfigured() {
  return Boolean(process.env.SUPABASE_URL && process.env.SUPABASE_SERVICE_ROLE_KEY);
}

function getClient() {
  if (client) return client;
  const url = process.env.SUPABASE_URL;
  const key = process.env.SUPABASE_SERVICE_ROLE_KEY;
  if (!url || !key) {
    throw new ValidationError([
      {
        field: 'storage',
        message: 'Image storage is not configured. Set SUPABASE_URL and SUPABASE_SERVICE_ROLE_KEY on the server.',
      },
    ]);
  }
  client = createClient(url, key, { auth: { persistSession: false, autoRefreshToken: false } });
  return client;
}

function kindConfig(kind) {
  const cfg = KINDS[kind];
  if (!cfg) {
    throw new ValidationError([{ field: 'kind', message: 'Invalid image type' }]);
  }
  return cfg;
}

function assertImageFile(file, cfg) {
  if (!file || !file.buffer || !file.buffer.length) {
    throw new ValidationError([{ field: 'image', message: `${cfg.label} is required` }]);
  }
  if (file.size > 5 * 1024 * 1024) {
    throw new ValidationError([{ field: 'image', message: `${cfg.label} must be 5 MB or smaller` }]);
  }
  const mime = String(file.mimetype || '').toLowerCase();
  if (mime && !ALLOWED_MIME.has(mime)) {
    throw new ValidationError([{ field: 'image', message: `${cfg.label} must be a JPG, PNG, or WebP image` }]);
  }
}

async function optimizeImage(buffer, cfg) {
  let meta;
  try {
    meta = await sharp(buffer, { failOn: 'none' }).rotate().metadata();
  } catch {
    throw new ValidationError([{ field: 'image', message: `${cfg.label} is not a valid image` }]);
  }
  if (!meta || !meta.width || !meta.height) {
    throw new ValidationError([{ field: 'image', message: `${cfg.label} is not a valid image` }]);
  }

  let out = await sharp(buffer, { failOn: 'none' })
    .rotate()
    .resize({ width: cfg.maxWidth, height: cfg.maxHeight, fit: cfg.fit, withoutEnlargement: true })
    .webp({ quality: cfg.quality, effort: 4 })
    .toBuffer();
  let info = await sharp(out).metadata();

  if (out.length > cfg.maxBytes && cfg.quality > 60) {
    out = await sharp(buffer, { failOn: 'none' })
      .rotate()
      .resize({ width: cfg.maxWidth, height: cfg.maxHeight, fit: cfg.fit, withoutEnlargement: true })
      .webp({ quality: 60, effort: 4 })
      .toBuffer();
    info = await sharp(out).metadata();
  }

  return {
    buffer: out,
    mimeType: 'image/webp',
    sizeBytes: out.length,
    width: info.width || meta.width,
    height: info.height || meta.height,
  };
}

function objectPath({ ownerId, memberId, kind }) {
  const cfg = kindConfig(kind);
  const id = crypto.randomUUID ? crypto.randomUUID() : crypto.randomBytes(16).toString('hex');
  return `members/${ownerId}/${memberId}/${cfg.folder}/${id}.webp`;
}

function stagedObjectPath({ ownerId, kind }) {
  const cfg = kindConfig(kind);
  const id = crypto.randomUUID ? crypto.randomUUID() : crypto.randomBytes(16).toString('hex');
  return `staging/${ownerId}/${cfg.folder}/${id}.webp`;
}

async function uploadOptimized({ ownerId, memberId, kind, file }) {
  const cfg = kindConfig(kind);
  assertImageFile(file, cfg);
  const optimized = await optimizeImage(file.buffer, cfg);
  const path = memberId
    ? objectPath({ ownerId, memberId, kind })
    : stagedObjectPath({ ownerId, kind });
  const supabase = getClient();

  const { error } = await supabase.storage.from(BUCKET).upload(path, optimized.buffer, {
    contentType: optimized.mimeType,
    upsert: false,
    cacheControl: '3600',
  });
  if (error) {
    throw new ValidationError([{ field: 'image', message: `Could not upload ${cfg.label.toLowerCase()}. Try again.` }]);
  }

  return {
    bucket: BUCKET,
    path,
    mimeType: optimized.mimeType,
    sizeBytes: optimized.sizeBytes,
    width: optimized.width,
    height: optimized.height,
    uploadedAt: new Date(),
  };
}

async function uploadMemberImage({ ownerId, memberId, kind, file }) {
  return uploadOptimized({ ownerId, memberId, kind, file });
}

/** Upload an image before the member exists; the returned metadata is staged. */
async function uploadStagedImage({ ownerId, kind, file }) {
  return uploadOptimized({ ownerId, kind, file });
}

/** Move a staged object to its final member path. Returns false on failure. */
async function moveObject(fromPath, toPath) {
  if (!fromPath || !toPath || fromPath === toPath) return true;
  urlCache.delete(fromPath);
  const supabase = getClient();
  const { error } = await supabase.storage.from(BUCKET).move(fromPath, toPath);
  if (error) {
    console.error('Supabase storage move failed:', fromPath, '->', toPath, error.message);
    return false;
  }
  return true;
}

async function removeObject(path) {
  if (!path) return;
  urlCache.delete(path);
  if (!isConfigured()) return;
  const supabase = getClient();
  const { error } = await supabase.storage.from(BUCKET).remove([path]);
  if (error) {
    console.error('Supabase storage remove failed:', path, error.message);
  }
}

// Signed URLs are short-lived but valid for an hour, and the same avatar is
// requested on every rooms refresh. Cache them briefly so a list of N members
// costs one Supabase call per path per hour instead of N calls per refresh.
const urlCache = new Map();
const CACHE_SKEW_MS = 60 * 1000;

function cachedUrl(path) {
  const hit = urlCache.get(path);
  if (!hit) return null;
  if (hit.expiresAt <= Date.now()) {
    urlCache.delete(path);
    return null;
  }
  return hit.url;
}

function rememberUrl(path, url) {
  if (!url) return;
  urlCache.set(path, {
    url,
    expiresAt: Date.now() + Math.max(SIGNED_URL_TTL * 1000 - CACHE_SKEW_MS, 0),
  });
}

async function signedUrl(path) {
  if (!path) return null;
  if (!isConfigured()) return null;
  const cached = cachedUrl(path);
  if (cached) return cached;
  const supabase = getClient();
  const { data, error } = await supabase.storage.from(BUCKET).createSignedUrl(path, SIGNED_URL_TTL);
  if (error || !data || !data.signedUrl) return null;
  rememberUrl(path, data.signedUrl);
  return data.signedUrl;
}

/**
 * Sign several object paths at once. Returns a Map of path -> signed URL (or
 * null for paths that could not be signed). Cached paths are skipped, and the
 * rest go out in a single Supabase request.
 */
async function signedUrls(paths = []) {
  const unique = [...new Set(paths.filter(Boolean))];
  const result = new Map();
  const missing = [];
  for (const path of unique) {
    const cached = cachedUrl(path);
    if (cached) result.set(path, cached);
    else missing.push(path);
  }
  if (!missing.length || !isConfigured()) return result;
  const supabase = getClient();
  const { data, error } = await supabase.storage.from(BUCKET).createSignedUrls(missing, SIGNED_URL_TTL);
  if (error || !Array.isArray(data)) return result;
  for (const item of data) {
    if (!item || !item.path || !item.signedUrl) continue;
    rememberUrl(item.path, item.signedUrl);
    result.set(item.path, item.signedUrl);
  }
  return result;
}

async function attachImageUrls(member) {
  if (!member) return member;
  const [avatarUrl, aadhaarFrontUrl, aadhaarBackUrl] = await Promise.all([
    signedUrl(member.avatar && member.avatar.path),
    signedUrl(member.aadhaarFront && member.aadhaarFront.path),
    signedUrl(member.aadhaarBack && member.aadhaarBack.path),
  ]);
  return {
    ...member,
    avatarUrl,
    aadhaarFrontUrl,
    aadhaarBackUrl,
    documentsComplete: Boolean(member.aadhaarFront && member.aadhaarFront.path && member.aadhaarBack && member.aadhaarBack.path),
    kycStatus: computeKycStatus(member),
  };
}

function hasAadhaarDocs(member) {
  return Boolean(member && member.aadhaarFront && member.aadhaarFront.path && member.aadhaarBack && member.aadhaarBack.path);
}

function computeKycStatus(member) {
  if (hasAadhaarDocs(member)) return member.kycStatus === 'verified' ? 'verified' : 'complete';
  return 'pending_documents';
}

module.exports = {
  BUCKET,
  KINDS,
  attachImageUrls,
  computeKycStatus,
  hasAadhaarDocs,
  kindConfig,
  memberObjectPath: objectPath,
  moveObject,
  optimizeImage,
  removeObject,
  signedUrl,
  signedUrls,
  uploadMemberImage,
  uploadStagedImage,
};
