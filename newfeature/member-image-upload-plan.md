# Member Image Upload Plan (Aadhaar + Avatar)

## Goal
Add member photo support for:
- **Aadhaar front image** (important)
- **Aadhaar back image** (important)
- **Person/avatar image** (optional, can be added/removed anytime)

Also support **"upload later"** when images are not available at member creation time.

This plan uses the **optimized design**: **Flutter -> Node API (auth/owner checks) -> Supabase Storage (private) + MongoDB metadata**.

---

## Product Rules (Final)

### Aadhaar images
- Aadhaar front + back are **required for KYC-complete** status.
- **Add member flow should request Aadhaar images by default**.
- If user does not have Aadhaar right now, allow saving member with **`kycStatus = "pending_documents"`** and show an **Upload Aadhaar** CTA later.
- Aadhaar images can be **replaced** later (re-upload).
- Aadhaar images should not be casually removable without replacement (to avoid accidental compliance/data loss).

### Avatar image
- Avatar is **optional**.
- Avatar can be **added, replaced, or removed anytime**.
- Removing avatar does **not** affect KYC status.

### Access / privacy
- Aadhaar images are sensitive: store in **private Supabase bucket**.
- Only authenticated owner can upload/view/delete their member images.
- Serve Aadhaar via **short-lived signed URLs**.

---

## Optimized Architecture (Recommended)

### Why this design
- Fits existing stack (Flutter + Node/Express + MongoDB + JWT).
- Keeps **Supabase service role key on server only**.
- Central place for validation, compression, ownership checks, cleanup.
- Avoids exposing private Aadhaar files publicly.

### Upload flow
1. User selects image in Flutter (camera/gallery).
2. Flutter compresses/resizes image locally (fast + less data).
3. Flutter uploads image to Node API (`multipart/form-data`) with auth token.
4. Node validates owner/member + file type/size + real image decoding.
5. Node optimizes image with `sharp` (WebP, resize, strip metadata).
6. Node uploads to Supabase Storage private bucket.
7. Node saves image metadata/path in MongoDB (`Member` document).
8. Node returns updated member with signed URLs for display.

### Display flow
1. Flutter requests member detail from Node API.
2. Node generates short-lived signed URLs for stored image paths.
3. Flutter renders avatar/Aadhaar thumbnails and full-screen preview.

---

## Supabase Requirements (What you need to configure)

## 1) Project + API keys
- Create a Supabase project.
- Copy from **Project Settings > API**:
  - `SUPABASE_URL`
  - `SUPABASE_SERVICE_ROLE_KEY` (**server only**, never in Flutter app)

## 2) Storage bucket
- Create bucket: `member-docs`
- **Public:** OFF (private bucket)
- **Allowed MIME types:** `image/jpeg, image/png, image/webp`
- **File size limit:** `5 MB` (server/app also compress before/after upload)

## 3) Storage policies (RLS)
- Bucket remains private.
- No public read/write policy required for this backend-mediated design.
- Backend uses service role key for upload/delete/signed URL generation.

## 4) Optional (not required for MVP)
- Supabase Image Transformations (Pro feature) can be used for on-the-fly thumbnails.
- Primary optimization should still be done in app/server (`sharp` + local compression).

## 5) Server environment variables
Add these to `.env` / deployment env:

```env
SUPABASE_URL=https://<project-ref>.supabase.co
SUPABASE_SERVICE_ROLE_KEY=<service-role-key>
SUPABASE_BUCKET_MEMBER_DOCS=member-docs
SUPABASE_SIGNED_URL_TTL_SECONDS=3600
```

---

## Data Model (MongoDB)

## Member image metadata (embedded object)
```js
{
  bucket: String,
  path: String,        // Supabase object path (source of truth)
  mimeType: String,    // e.g. image/webp
  sizeBytes: Number,
  width: Number,
  height: Number,
  uploadedAt: Date
}
```

## Member fields to add
- `avatar` (optional)
- `aadhaarFront` (optional in DB, required for KYC complete)
- `aadhaarBack` (optional in DB, required for KYC complete)
- `kycStatus` = `pending_documents | complete | verified | rejected` (default `pending_documents`)
- `documentsNote` (optional)

## Derived/API fields (not stored)
- `avatarUrl`
- `aadhaarFrontUrl`
- `aadhaarBackUrl`
- `documentsComplete` (true only when both Aadhaar images exist)

---

## Storage Path Convention

Use owner-scoped, unique paths:
- `members/{ownerId}/{memberId}/avatar/{uuid}.webp`
- `members/{ownerId}/{memberId}/aadhaar/front/{uuid}.webp`
- `members/{ownerId}/{memberId}/aadhaar/back/{uuid}.webp`

Benefits:
- easy ownership tracing
- no filename collisions
- safe replacement (new UUID path each upload)

---

## API Design (Node/Express)

## Image endpoints (multipart, auth required)
- `POST /api/members/:id/images/avatar` (field: `image`)
- `POST /api/members/:id/images/aadhaar-front` (field: `image`)
- `POST /api/members/:id/images/aadhaar-back` (field: `image`)
- `DELETE /api/members/:id/images/avatar`

## Behavior
- Validate `memberId` and ownership (`ownerId` from JWT).
- Accept only valid image uploads.
- Optimize image, upload to Supabase, save metadata in Mongo.
- If replacing an existing image:
  1. upload new file
  2. save member with new metadata
  3. delete old Supabase object (best-effort)
- Deleting avatar clears avatar metadata and removes object.
- Aadhaar delete endpoint is **not** exposed for MVP (replace-only) to prevent accidental KYC loss.

## Response
Return updated member payload including:
- image metadata
- signed URLs
- `kycStatus`
- `documentsComplete`

---

## Flutter App UX / Flow

## Add Member (new flow)
1. **Step 1: Member details** (existing form fields)
2. **Step 2: Documents**
   - Aadhaar Front picker (camera/gallery) *(requested/required in UI)*
   - Aadhaar Back picker (camera/gallery) *(requested/required in UI)*
   - Avatar picker (optional)
   - Actions:
     - **Save & Upload**
     - **Save, Upload Later** (creates member with pending KYC)

## Upload flow (current, staged)
1. User picks images in the add-member form (Aadhaar front/back required, avatar optional).
2. User taps **Upload** on any tile, or **Upload all images**.
3. Flutter compresses locally; Node re-encodes with `sharp` and uploads to the private bucket under `staging/{ownerId}/{folder}/{uuid}.webp`.
4. The server stores a `StagedImage` record (id + metadata, 2h TTL) and returns the upload id + signed preview.
5. On **Add member**, the client sends `stagedImages: { avatar|aadhaar_front|aadhaar_back: <uploadId> }` together with the member details.
6. `createMember` moves each staged object into `members/{ownerId}/{memberId}/{folder}/{uuid}.webp`, deletes the staging record, and sets the member image metadata.
7. Member is created with `kycStatus` recomputed from the images that were linked.

## Member Detail screen (current behaviour)
- The details page keeps a single "Documents & photo" card: profile photo + a
  simple document surface. No separate parent-info or document cards.
- Profile photo: avatar row with Add/Change, remove and a new **edit (pencil)**
  icon that opens the avatar upload flow directly.
- Aadhaar: when `documentsComplete` is false the card shows an info row + **Upload**
  button; tapping it opens the new `MemberDocumentUploadPage`, which uploads the
  missing side(s) and lets the owner enter/save the Aadhaar card number.
- When the documents are uploaded, the card shows a **View documents** button that
  opens the new `MemberDocumentGalleryPage` (swipeable full-screen viewer for
  Aadhaar front/back).

## Upload later flow
- Member is created successfully without blocking rent setup.
- Member detail shows:
  - `Aadhaar Pending` badge
  - `Upload Aadhaar` button
  - per-slot upload buttons (front/back)

## Member Detail screen
- Avatar in header (fallback initials)
- Documents section:
  - Aadhaar Front card (view/replace/upload)
  - Aadhaar Back card (view/replace/upload)
  - Avatar actions (add/replace/remove)
- Tap image to open full-screen preview

## Error handling / UX
- Per-image progress indicator
- Retry on failed upload
- Clear message when storage is not configured on server
- Do not lose member form data after partial upload failure

---

## Image Optimization (Best Practice)

## On device (Flutter) before upload
- Compress/resize before sending:
  - Avatar: max 512x512, quality ~75, target < 150 KB
  - Aadhaar: max long edge 1600px, quality ~80, target < 500 KB
- Preserve readability (especially Aadhaar text)
- Strip EXIF/GPS metadata

## On server (Node + sharp) before storage
- Validate real image by decoding
- Auto-rotate, strip metadata
- Resize:
  - Avatar: 512x512 cover
  - Aadhaar: max 1600x1600 inside (no enlargement)
- Convert to WebP
  - Avatar quality ~72
  - Aadhaar quality ~78 (fallback lower if needed)
- Enforce hard max upload size (5 MB)

## Serving/performance
- Store optimized image (not raw original)
- Signed URLs with short TTL (1 hour default)
- Return avatar URL in lists only when needed; prefer Aadhaar URLs only in detail view
- Use thumbnails for list/avatar UI (future enhancement)

---

## Security & Compliance Notes (Aadhaar)

- Keep bucket private.
- Never expose `SUPABASE_SERVICE_ROLE_KEY` to Flutter/mobile clients.
- Require auth on all image routes.
- Enforce owner-member ownership check on every upload/delete/read.
- Do not log signed URLs or raw image buffers.
- Use short signed URL TTL.
- Delete replaced/removed files from Supabase to avoid orphaned sensitive data.
- Validate MIME + actual image content (not extension only).

---

## Implementation Phases (Recommended)

### Phase 1 - Backend foundation (done)
- [x] Create new feature folder and plan file
- [x] Add Supabase env vars to `.env.example`
- [x] Add dependencies (`@supabase/supabase-js`, `multer`, `sharp`)
- [x] Extend `Member` schema with image metadata + KYC fields
- [x] Add storage service for optimize/upload/sign/delete
- [x] Add member image upload/delete routes
- [x] Return signed URLs + KYC fields in member detail response

### Phase 2 - Flutter integration
- [x] Add image picker/compression dependencies in Flutter
- [x] Add API methods for multipart upload/delete image
- [x] Extend Flutter `MemberProfile` model for image/KYC fields
- [x] Build member detail Documents UI (view/upload/replace/remove avatar)
- [x] Build add-member documents step (Aadhaar required in UI + upload later option)
- [x] Add local image compression before upload
- [x] Add progress, retry, and error states

### Phase 3 - Hardening / QA
- [ ] Add rate limiting for image endpoints
- [ ] Add orphan cleanup strategy (if DB save fails after upload)
- [ ] Add audit trail (optional)
- [ ] Test with real Supabase bucket and mobile devices
- [ ] Test edge cases (large files, bad format, slow network, expired signed URL)

---

## Progress Checklist (Execution Tracker)

## Planning / Setup
- [x] New feature folder created (`newfeature/`)
- [x] Plan markdown file created
- [x] Optimized design documented
- [x] Supabase requirements documented

## Backend (Node/Express/Mongo)
- [x] `Member` schema updated for avatar/Aadhaar/KYC
- [x] `StagedImage` schema added for pre-member uploads (TTL 2h)
- [x] Storage service added (`sharp` + Supabase upload/signed URL/delete)
- [x] Image upload route added
- [x] Avatar delete route added
- [x] Member detail response includes signed URLs + KYC info
- [x] Basic server-side validation for file type/size/image decoding
- [x] Replace-image cleanup (delete old object) implemented
- [x] Automated tests for image/KYC logic added (`test/storage.test.js`)
- [x] Staged upload -> member create link flow added
- [ ] Rate limiting added
- [ ] Route-level image endpoint tests

## Flutter
- [x] API client methods added for image upload/delete
- [x] Member profile model supports image/KYC fields
- [x] Add-member Aadhaar upload UI (required in flow, upload-later supported)
- [x] Member detail image management UI
- [x] Local compression before upload
- [x] Upload progress + retry UX
- [x] Web-safe image preview + upload (blob URLs / bytes, `kIsWeb` guards)
- [x] Individual per-image upload buttons + single `Upload all images` button on add form
- [x] Staged uploads linked to the new member in the create request
- [x] Errors surfaced via toast (no inline error banner)
- [ ] Manual QA on Android device

## Supabase / Ops
- [ ] Supabase project created
- [ ] `member-docs` private bucket created
- [ ] Bucket MIME/size limits configured
- [ ] `SUPABASE_URL` configured in server env
- [ ] `SUPABASE_SERVICE_ROLE_KEY` configured in server env
- [ ] End-to-end upload/view/delete tested

## Verification (local)
- [x] `flutter analyze` - no issues
- [x] `npm run lint` - clean
- [x] `npm test` - 14 passing tests
- [ ] Manual QA on Android device
- [ ] End-to-end upload against the real Supabase bucket

---

## Definition of Done (MVP)
- Member can be created even if Aadhaar is unavailable (saved as pending documents).
- Aadhaar front/back can be uploaded later from member detail.
- Avatar can be added/replaced/removed anytime.
- Images are compressed and stored in private Supabase bucket.
- Mongo stores only metadata/paths; API serves signed URLs.
- Unauthorized users cannot access another owner's member images.
- UI clearly shows KYC pending/complete state.
