'use client';

// Video Upload Page

import { useEffect, useState, useRef } from 'react';
import { Upload, X, Film, Image as ImageIcon, ShieldAlert } from 'lucide-react';
import { StorageService } from '@/lib/firebase/storage';
import {
  collection, doc, getDocs, increment, onSnapshot, orderBy, query,
  serverTimestamp, setDoc, updateDoc, writeBatch,
} from 'firebase/firestore';
import { onAuthStateChanged } from 'firebase/auth';
import { db, auth } from '@/lib/firebase/config';
import { useRouter } from 'next/navigation';

interface ModerationVerdict {
  safe: boolean;
  requiresReview: boolean;
  severity: 'low' | 'medium' | 'high' | 'critical';
  recommendedAction: 'allow' | 'monitor' | 'review' | 'block';
  reasons: string[];
}

// Calls the real moderation backend (services/moderation) before publishing.
// This is a pre-flight UX check only — the authoritative enforcement pass
// runs server-side and unconditionally in Cloud Functions
// (functions/main.py moderate_video_on_upload) regardless of what happens
// here, so a network failure here can't be used to bypass moderation.
async function checkModeration(
  title: string,
  description: string,
  thumbnailUri: string
): Promise<ModerationVerdict | null> {
  const apiUrl = process.env.NEXT_PUBLIC_MODERATION_API_URL;
  if (!apiUrl) return null;

  try {
    const idToken = await auth?.currentUser?.getIdToken();
    if (!idToken) return null;

    const res = await fetch(`${apiUrl}/v1/moderate/video`, {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', Authorization: `Bearer ${idToken}` },
      body: JSON.stringify({ title, description, thumbnailUri }),
      signal: AbortSignal.timeout(5000),
    });
    if (!res.ok) return null;
    return await res.json();
  } catch {
    return null;
  }
}

const CATEGORIES: { label: string; value: string }[] = [
  { label: 'Entertainment', value: 'entertainment' },
  { label: 'Gaming', value: 'gaming' },
  { label: 'Music', value: 'music' },
  { label: 'Sports', value: 'sports' },
  { label: 'News', value: 'news' },
  { label: 'Education', value: 'education' },
  { label: 'Technology', value: 'technology' },
  { label: 'Cooking', value: 'cooking' },
  { label: 'Food & Drink', value: 'food' },
  { label: 'Travel', value: 'travel' },
  { label: 'Comedy', value: 'comedy' },
  { label: 'Movies', value: 'movies' },
  { label: 'TV Shows', value: 'tv_shows' },
  { label: 'Lifestyle', value: 'lifestyle' },
  { label: 'Fashion & Style', value: 'fashion' },
  { label: 'Other', value: 'other' },
];

function readVideoDuration(file: File): Promise<number> {
  return new Promise((resolve) => {
    const video = document.createElement('video');
    const objectUrl = URL.createObjectURL(file);
    const finish = (value: number) => {
      URL.revokeObjectURL(objectUrl);
      resolve(value);
    };
    video.preload = 'metadata';
    video.onloadedmetadata = () => finish(Number.isFinite(video.duration) ? video.duration : 0);
    video.onerror = () => finish(0);
    video.src = objectUrl;
  });
}

function localDateTimeValue(date: Date): string {
  const pad = (value: number) => String(value).padStart(2, '0');
  return `${date.getFullYear()}-${pad(date.getMonth() + 1)}-${pad(date.getDate())}T${pad(date.getHours())}:${pad(date.getMinutes())}`;
}

function regionCodes(value: string): string[] {
  const seen = new Set<string>();
  return value
    .split(/[\s,;]+/)
    .map((code) => code.trim().toUpperCase())
    .filter((code) => {
      if (!/^[A-Z]{2}$/.test(code) || seen.has(code)) return false;
      seen.add(code);
      return true;
    });
}

const UploadPage = () => {
  const router = useRouter();
  const [videoFile, setVideoFile] = useState<File | null>(null);
  const [thumbnailFile, setThumbnailFile] = useState<File | null>(null);
  const [title, setTitle] = useState('');
  const [description, setDescription] = useState('');
  const [category, setCategory] = useState('entertainment');
  const [tags, setTags] = useState<string[]>([]);
  const [tagInput, setTagInput] = useState('');
  const [visibility, setVisibility] = useState<'public' | 'unlisted' | 'private'>('public');
  const [ageRestricted, setAgeRestricted] = useState(false);
  const [madeForKids, setMadeForKids] = useState(false);
  const [commentsEnabled, setCommentsEnabled] = useState(true);
  const [allowEmbedding, setAllowEmbedding] = useState(true);
  const [notifySubscribers, setNotifySubscribers] = useState(true);
  const [language, setLanguage] = useState('en');
  const [license, setLicense] = useState('standard');
  const [isPremiere, setIsPremiere] = useState(false);
  const [scheduleEnabled, setScheduleEnabled] = useState(false);
  const [scheduledAt, setScheduledAt] = useState('');
  const [blockedRegionInput, setBlockedRegionInput] = useState('');
  const [videoDuration, setVideoDuration] = useState(0);
  const [publishedVideoId, setPublishedVideoId] = useState<string | null>(null);
  const [processingStatus, setProcessingStatus] = useState('uploaded');
  const [playlistChoices, setPlaylistChoices] = useState<{ id: string; title: string }[]>([]);
  const [selectedPlaylistIds, setSelectedPlaylistIds] = useState<string[]>([]);
  const [authReady, setAuthReady] = useState(false);
  const [isSignedIn, setIsSignedIn] = useState(false);
  const [uploadProgress, setUploadProgress] = useState(0);
  const [isUploading, setIsUploading] = useState(false);
  const [isCheckingModeration, setIsCheckingModeration] = useState(false);
  const [error, setError] = useState('');
  const [moderationWarning, setModerationWarning] = useState<ModerationVerdict | null>(null);

  const videoInputRef = useRef<HTMLInputElement>(null);
  const thumbnailInputRef = useRef<HTMLInputElement>(null);

  const categories = CATEGORIES;

  useEffect(() => {
    const uid = auth?.currentUser?.uid;
    if (!isSignedIn || !uid || !db) return;
    let cancelled = false;
    getDocs(query(collection(db, 'users', uid, 'playlists'), orderBy('updatedAt', 'desc')))
      .then((snap) => {
        if (cancelled) return;
        setPlaylistChoices(snap.docs.map((playlist) => ({
          id: playlist.id,
          title: String(playlist.data().title ?? 'Untitled playlist'),
        })));
      })
      .catch(() => {
        if (!cancelled) setPlaylistChoices([]);
      });
    return () => { cancelled = true; };
  }, [isSignedIn]);

  useEffect(() => {
    if (!publishedVideoId || !db) return;
    return onSnapshot(doc(db, 'videos', publishedVideoId), (snap) => {
      setProcessingStatus(String(snap.data()?.processingStatus ?? 'uploaded'));
    });
  }, [publishedVideoId]);

  useEffect(() => {
    const unsubscribe = onAuthStateChanged(auth, (user) => {
      setIsSignedIn(!!user);
      setAuthReady(true);
    });
    return unsubscribe;
  }, []);

  const acceptVideo = async (file: File) => {
    const validation = StorageService.validateVideo(file);
    if (!validation.valid) {
      setError(validation.error || 'Invalid video file');
      return;
    }
    const duration = await readVideoDuration(file);
    if (duration > 12 * 60 * 60) {
      setError('Video is too long (max 12 hours).');
      return;
    }
    setVideoDuration(duration);
    setVideoFile(file);
    setError('');
  };

  const handleVideoSelect = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (file) void acceptVideo(file);
  };

  const handleThumbnailSelect = (e: React.ChangeEvent<HTMLInputElement>) => {
    const file = e.target.files?.[0];
    if (file) {
      const validation = StorageService.validateImage(file);
      if (!validation.valid) {
        setError(validation.error || 'Invalid image file');
        return;
      }
      setThumbnailFile(file);
      setError('');
    }
  };

  const handleDrop = (e: React.DragEvent) => {
    e.preventDefault();
    const file = e.dataTransfer.files[0];
    if (file) void acceptVideo(file);
  };

  const addTag = () => {
    const next = tagInput.trim();
    if (next && !tags.includes(next) && tags.length < 15 && next.length <= 30) {
      setTags([...tags, next]);
      setTagInput('');
    }
  };

  const removeTag = (tagToRemove: string) => {
    setTags(tags.filter((tag) => tag !== tagToRemove));
  };

  const handleSubmit = async (e: React.FormEvent) => {
    e.preventDefault();

    if (!videoFile) {
      setError('Please select a video file');
      return;
    }

    if (!title.trim()) {
      setError('Please enter a video title');
      return;
    }
    if (title.trim().length > 100) {
      setError('Titles can be up to 100 characters.');
      return;
    }
    if (isPremiere && !scheduleEnabled) {
      setError('A premiere needs a publish time.');
      return;
    }
    if (scheduleEnabled && !scheduledAt) {
      setError('Choose a publish time.');
      return;
    }
    if (scheduleEnabled && new Date(scheduledAt).getTime() <= Date.now()) {
      setError('Choose a future publish time.');
      return;
    }

    // Require an authenticated user — uploads are owner-scoped in Storage rules
    // and anonymous uploads would be rejected by the security rules anyway.
    const uid = auth?.currentUser?.uid;
    if (!uid) {
      setError('Please sign in to upload a video.');
      router.push('/login');
      return;
    }

    setError('');
    setModerationWarning(null);

    // Pre-flight moderation check — gives the creator immediate feedback
    // instead of silently publishing and finding out later via a strike.
    // Only hard-blocks on a clear 'block' verdict; 'review' still publishes
    // (server-side enforcement already queues it for admin review) but
    // shows a warning so the creator knows why.
    // Note: the thumbnail hasn't been uploaded yet at this point, so there's
    // no URL to pass — the title/description text pass is still meaningful
    // pre-flight signal; the server-side Cloud Function trigger re-checks
    // everything (including the final thumbnailURL) once the doc is created.
    setIsCheckingModeration(true);
    const verdict = await checkModeration(title, description, '');
    setIsCheckingModeration(false);

    if (verdict && verdict.recommendedAction === 'block') {
      setError(
        `This video can't be published: ${verdict.reasons[0] || 'it violates community guidelines'}.`
      );
      return;
    }
    if (verdict && verdict.requiresReview) {
      setModerationWarning(verdict);
    }

    setIsUploading(true);

    try {
      const videoId = crypto.randomUUID();
      const bucket = process.env.NEXT_PUBLIC_FIREBASE_STORAGE_BUCKET;
      if (!bucket) throw new Error('Firebase Storage bucket is not configured.');
      const sourcePath = `gs://${bucket}/temp_uploads/${uid}/${videoId}/source.mp4`;

      // Upload the raw source into owner-only quarantine. No download token is
      // minted; only trusted processing services can read or publish it.
      await StorageService.uploadVideo(
        videoFile,
        uid,
        videoId,
        (progress) => setUploadProgress(progress.progress)
      );

      let thumbnailURL = '';
      if (thumbnailFile) {
        thumbnailURL = await StorageService.uploadThumbnail(thumbnailFile, uid, videoId);
      }

      const blockedRegions = regionCodes(blockedRegionInput);
      const isScheduled = scheduleEnabled && Boolean(scheduledAt);
      const publicationStatus = isScheduled ? 'scheduled' : visibility;
      const safeDuration = Number.isFinite(videoDuration) && videoDuration > 0 ? Math.round(videoDuration) : 0;
      const docData: Record<string, unknown> = {
        title: title.trim().slice(0, 100),
        description: description.trim().slice(0, 5000),
        sourcePath,
        creatorId: uid,
        userId: uid,
        ownerUid: uid,
        channelId: uid,
        channelName: auth.currentUser?.displayName ?? '',
        viewCount: 0,
        likeCount: 0,
        dislikeCount: 0,
        commentCount: 0,
        shareCount: 0,
        totalWatchTime: 0,
        duration: safeDuration,
        createdAt: serverTimestamp(),
        uploadedAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
        tags,
        category,
        isLive: false,
        isShort: safeDuration > 0 && safeDuration <= 60,
        privacyStatus: visibility,
        visibility: publicationStatus,
        isPublic: visibility === 'public' && !isScheduled,
        ageRestricted,
        madeForKids,
        commentsEnabled,
        allowComments: commentsEnabled,
        likesEnabled: true,
        downloadsEnabled: false,
        isPremiere: isPremiere && isScheduled,
        status: publicationStatus,
        processingStatus: 'uploaded',
        language,
        license,
        allowEmbedding,
        notifySubscribers,
      };

      if (thumbnailURL) {
        docData.thumbnailURL = thumbnailURL;
        docData.thumbnailUrl = thumbnailURL;
      }
      if (isScheduled) docData.scheduledAt = new Date(scheduledAt);
      if (blockedRegions.length > 0) docData.blockedRegions = blockedRegions;

      // Commit metadata and the immutable processing marker together. The
      // marker is written last logically and deterministically, so retries
      // cannot create duplicate videos or transcode jobs.
      const batch = writeBatch(db);
      batch.set(doc(db, 'videos', videoId), docData);
      batch.set(doc(db, 'uploads', videoId), {
        videoId,
        ownerUid: uid,
        sourcePath,
        status: 'uploaded',
        createdAt: serverTimestamp(),
        updatedAt: serverTimestamp(),
      });
      await batch.commit();

      if (selectedPlaylistIds.length > 0) {
        try {
          await Promise.all(selectedPlaylistIds.map(async (playlistId) => {
            await setDoc(doc(db, 'users', uid, 'playlists', playlistId, 'videos', videoId), {
              videoId,
              title: title.trim().slice(0, 100),
              thumbnailURL,
              addedAt: serverTimestamp(),
            });
            await updateDoc(doc(db, 'users', uid, 'playlists', playlistId), {
              videoCount: increment(1),
              ...(thumbnailURL ? { thumbnailURL } : {}),
              updatedAt: serverTimestamp(),
            });
          }));
        } catch (playlistError) {
          console.warn('Playlist attach failed after upload:', playlistError);
        }
      }

      console.log('✅ Video accepted for processing:', videoId);

      // Reset form
      setVideoFile(null);
      setThumbnailFile(null);
      setTitle('');
      setDescription('');
      setTags([]);
      setUploadProgress(0);
      setIsUploading(false);
      setAgeRestricted(false);
      setMadeForKids(false);
      setIsPremiere(false);
      setScheduleEnabled(false);
      setScheduledAt('');
      setVideoDuration(0);
      setPublishedVideoId(videoId);
    } catch (error) {
      console.error('Upload error:', error);
      const message = error instanceof Error ? error.message : 'Upload failed. Please try again.';
      setError(message);
      setIsUploading(false);
    }
  };

  if (!authReady) {
    return (
      <div className="max-w-5xl mx-auto p-6">
        <p className="text-sm text-[rgb(var(--color-text-secondary))]">Checking your account…</p>
      </div>
    );
  }

  if (!isSignedIn) {
    return (
      <div className="max-w-5xl mx-auto p-6">
        <h1 className="text-2xl font-bold text-[rgb(var(--color-text-primary))] mb-3">Upload Video</h1>
        <p className="text-sm text-[rgb(var(--color-text-secondary))] mb-4">Sign in to upload a video.</p>
        <button
          type="button"
          onClick={() => router.push('/login')}
          className="px-4 py-2 bg-[rgb(var(--color-primary))] text-white rounded-lg"
        >
          Sign in
        </button>
      </div>
    );
  }

  if (publishedVideoId) {
    return (
      <div className="max-w-5xl mx-auto p-6">
        <h1 className="text-2xl font-bold text-[rgb(var(--color-text-primary))] mb-3">
          {processingStatus === 'ready' || processingStatus === 'completed'
            ? 'Your video is ready'
            : processingStatus === 'transcode_failed' || processingStatus === 'failed'
              ? 'Processing failed'
              : 'Video uploaded'}
        </h1>
        <p className="text-sm text-[rgb(var(--color-text-secondary))] mb-6">
          {processingStatus === 'ready' || processingStatus === 'completed'
            ? 'It is published and ready to watch.'
            : processingStatus === 'transcode_failed' || processingStatus === 'failed'
              ? 'The file uploaded, but transcoding failed. Try the upload again.'
              : 'Your video is processing. This page updates when it is ready.'}
        </p>
        <div className="flex flex-wrap gap-3">
          <button
            type="button"
            disabled={processingStatus === 'transcode_failed' || processingStatus === 'failed'}
            onClick={() => router.push(`/watch/${publishedVideoId}`)}
            className="px-4 py-2 bg-[rgb(var(--color-primary))] text-white rounded-lg disabled:opacity-40"
          >
            View video
          </button>
          <button
            type="button"
            onClick={() => router.push('/studio/videos')}
            className="px-4 py-2 bg-[rgb(var(--color-surface))] rounded-lg"
          >
            Go to studio
          </button>
          <button
            type="button"
            onClick={() => {
              setProcessingStatus('uploaded');
              setPublishedVideoId(null);
            }}
            className="px-4 py-2 bg-[rgb(var(--color-surface))] rounded-lg"
          >
            Upload another
          </button>
        </div>
      </div>
    );
  }

  return (
    <div className="max-w-5xl mx-auto p-6">
      <h1 className="text-2xl font-bold text-[rgb(var(--color-text-primary))] mb-6">
        Upload Video
      </h1>

      <form onSubmit={handleSubmit} className="space-y-6">
        {/* Video Upload */}
        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Video File *
          </label>

          {!videoFile ? (
            <div
              onDrop={handleDrop}
              onDragOver={(e) => e.preventDefault()}
              onClick={() => videoInputRef.current?.click()}
              className="border-2 border-dashed border-[rgb(var(--color-border))] rounded-lg p-12 text-center cursor-pointer hover:border-[rgb(var(--color-primary))] hover:bg-[rgb(var(--color-surface))] transition-colors"
            >
              <Film size={48} className="mx-auto mb-4 text-[rgb(var(--color-text-secondary))]" />
              <p className="text-sm text-[rgb(var(--color-text-primary))] mb-1">
                Drag and drop video file or click to browse
              </p>
              <p className="text-xs text-[rgb(var(--color-text-secondary))]">
                MP4, MOV, or WebM (max 2GB, 12 hours)
              </p>
            </div>
          ) : (
            <div className="flex items-center gap-4 p-4 bg-[rgb(var(--color-surface))] rounded-lg">
              <Film size={24} className="text-[rgb(var(--color-primary))]" />
              <div className="flex-1">
                <p className="text-sm font-medium text-[rgb(var(--color-text-primary))]">
                  {videoFile.name}
                </p>
                <p className="text-xs text-[rgb(var(--color-text-secondary))]">
                  {StorageService.formatFileSize(videoFile.size)}
                </p>
              </div>
              <button
                type="button"
                onClick={() => {
                  setVideoFile(null);
                  setVideoDuration(0);
                }}
                className="p-1 hover:bg-[rgb(var(--color-surface-hover))] rounded-full"
              >
                <X size={20} className="text-[rgb(var(--color-text-secondary))]" />
              </button>
            </div>
          )}

          <input
            ref={videoInputRef}
            type="file"
            accept="video/*"
            onChange={handleVideoSelect}
            className="hidden"
          />
        </div>

        {/* Thumbnail Upload */}
        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Thumbnail (Optional)
          </label>

          {!thumbnailFile ? (
            <button
              type="button"
              onClick={() => thumbnailInputRef.current?.click()}
              className="flex items-center gap-2 px-4 py-2 bg-[rgb(var(--color-surface))] rounded-lg hover:bg-[rgb(var(--color-surface-hover))] transition-colors"
            >
              <ImageIcon size={20} className="text-[rgb(var(--color-text-primary))]" />
              <span className="text-sm text-[rgb(var(--color-text-primary))]">
                Upload Thumbnail
              </span>
            </button>
          ) : (
            <div className="flex items-center gap-4 p-4 bg-[rgb(var(--color-surface))] rounded-lg">
              <img
                src={URL.createObjectURL(thumbnailFile)}
                alt="Thumbnail"
                className="w-20 h-12 object-cover rounded"
              />
              <div className="flex-1">
                <p className="text-sm font-medium text-[rgb(var(--color-text-primary))]">
                  {thumbnailFile.name}
                </p>
                <p className="text-xs text-[rgb(var(--color-text-secondary))]">
                  {StorageService.formatFileSize(thumbnailFile.size)}
                </p>
              </div>
              <button
                type="button"
                onClick={() => setThumbnailFile(null)}
                className="p-1 hover:bg-[rgb(var(--color-surface-hover))] rounded-full"
              >
                <X size={20} className="text-[rgb(var(--color-text-secondary))]" />
              </button>
            </div>
          )}

          <input
            ref={thumbnailInputRef}
            type="file"
            accept="image/*"
            onChange={handleThumbnailSelect}
            className="hidden"
          />
        </div>

        {/* Title */}
        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Title *
          </label>
          <input
            type="text"
            value={title}
            onChange={(e) => setTitle(e.target.value.slice(0, 100))}
            placeholder="Enter video title"
            maxLength={100}
            className="w-full px-4 py-2 bg-[rgb(var(--color-surface))] border border-[rgb(var(--color-border))] rounded-lg text-sm text-[rgb(var(--color-text-primary))] placeholder:text-[rgb(var(--color-text-tertiary))] focus:border-[rgb(var(--color-primary))] outline-none"
            required
          />
          <p className="mt-1 text-xs text-[rgb(var(--color-text-secondary))]">{title.length}/100</p>
        </div>

        {/* Description */}
        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Description
          </label>
          <textarea
            value={description}
            onChange={(e) => setDescription(e.target.value.slice(0, 5000))}
            placeholder="Tell viewers about your video"
            rows={5}
            maxLength={5000}
            className="w-full px-4 py-2 bg-[rgb(var(--color-surface))] border border-[rgb(var(--color-border))] rounded-lg text-sm text-[rgb(var(--color-text-primary))] placeholder:text-[rgb(var(--color-text-tertiary))] focus:border-[rgb(var(--color-primary))] outline-none resize-none"
          />
        </div>

        {/* Category */}
        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Category
          </label>
          <select
            value={category}
            onChange={(e) => setCategory(e.target.value)}
            className="w-full px-4 py-2 bg-[rgb(var(--color-surface))] border border-[rgb(var(--color-border))] rounded-lg text-sm text-[rgb(var(--color-text-primary))] focus:border-[rgb(var(--color-primary))] outline-none"
          >
            {categories.map((cat) => (
              <option key={cat.value} value={cat.value}>
                {cat.label}
              </option>
            ))}
          </select>
        </div>

        {/* Tags */}
        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Tags
          </label>
          <div className="flex gap-2 mb-2">
            <input
              type="text"
              value={tagInput}
              onChange={(e) => setTagInput(e.target.value)}
              onKeyPress={(e) => e.key === 'Enter' && (e.preventDefault(), addTag())}
              placeholder="Add tag"
              className="flex-1 px-4 py-2 bg-[rgb(var(--color-surface))] border border-[rgb(var(--color-border))] rounded-lg text-sm text-[rgb(var(--color-text-primary))] placeholder:text-[rgb(var(--color-text-tertiary))] focus:border-[rgb(var(--color-primary))] outline-none"
            />
            <button
              type="button"
              onClick={addTag}
              className="px-4 py-2 bg-[rgb(var(--color-primary))] text-white rounded-lg hover:bg-[rgb(var(--color-primary-hover))] transition-colors"
            >
              Add
            </button>
          </div>

          {tags.length > 0 && (
            <div className="flex flex-wrap gap-2">
              {tags.map((tag) => (
                <span
                  key={tag}
                  className="flex items-center gap-1 px-3 py-1 bg-[rgb(var(--color-surface))] rounded-full text-sm"
                >
                  <span className="text-[rgb(var(--color-text-primary))]">#{tag}</span>
                  <button
                    type="button"
                    onClick={() => removeTag(tag)}
                    className="hover:text-[rgb(var(--color-primary))]"
                  >
                    <X size={14} />
                  </button>
                </span>
              ))}
            </div>
          )}
        </div>

        {/* Visibility */}
        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Visibility
          </label>
          <div className="space-y-2">
            {(['public', 'unlisted', 'private'] as const).map((v) => (
              <label key={v} className="flex items-center gap-3 cursor-pointer">
                <input
                  type="radio"
                  name="visibility"
                  value={v}
                  checked={visibility === v}
                  onChange={() => setVisibility(v)}
                  className="w-4 h-4 accent-[rgb(var(--color-primary))]"
                />
                <div>
                  <span className="text-sm font-medium text-[rgb(var(--color-text-primary))] capitalize">{v}</span>
                  <p className="text-xs text-[rgb(var(--color-text-secondary))]">
                    {v === 'public' ? 'Anyone can watch' : v === 'unlisted' ? 'Only people with the link' : 'Only you'}
                  </p>
                </div>
              </label>
            ))}
          </div>
        </div>

        {/* Audience */}
        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Audience
          </label>
          <div className="space-y-2">
            <label className="flex items-center gap-3 cursor-pointer">
              <input
                type="checkbox"
                checked={madeForKids}
                onChange={(e) => { setMadeForKids(e.target.checked); if (e.target.checked) setAgeRestricted(false); }}
                className="w-4 h-4"
              />
              <div>
                <span className="text-sm font-medium text-[rgb(var(--color-text-primary))]">Made for kids</span>
                <p className="text-xs text-[rgb(var(--color-text-secondary))]">Personalization features disabled (COPPA)</p>
              </div>
            </label>
            <label className="flex items-center gap-3 cursor-pointer">
              <input
                type="checkbox"
                checked={ageRestricted}
                onChange={(e) => { setAgeRestricted(e.target.checked); if (e.target.checked) setMadeForKids(false); }}
                className="w-4 h-4"
              />
              <div>
                <span className="text-sm font-medium text-[rgb(var(--color-text-primary))]">Age-restrict this video (18+)</span>
                <p className="text-xs text-[rgb(var(--color-text-secondary))]">Only viewers 18+ can watch this video</p>
              </div>
            </label>
          </div>
        </div>

        {/* Comments */}
        <label className="flex items-center gap-3 cursor-pointer">
          <input
            type="checkbox"
            checked={commentsEnabled}
            onChange={(e) => setCommentsEnabled(e.target.checked)}
            className="w-4 h-4"
          />
          <span className="text-sm text-[rgb(var(--color-text-primary))]">Allow comments</span>
        </label>

        <label className="flex items-center gap-3 cursor-pointer">
          <input
            type="checkbox"
            checked={allowEmbedding}
            onChange={(e) => setAllowEmbedding(e.target.checked)}
            className="w-4 h-4"
          />
          <span className="text-sm text-[rgb(var(--color-text-primary))]">Allow embedding</span>
        </label>

        <label className="flex items-center gap-3 cursor-pointer">
          <input
            type="checkbox"
            checked={notifySubscribers}
            onChange={(e) => setNotifySubscribers(e.target.checked)}
            className="w-4 h-4"
          />
          <span className="text-sm text-[rgb(var(--color-text-primary))]">Notify subscribers</span>
        </label>

        {playlistChoices.length > 0 && (
          <div>
            <p className="text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">Playlists</p>
            <div className="space-y-2">
              {playlistChoices.map((playlist) => (
                <label key={playlist.id} className="flex items-center gap-3 cursor-pointer">
                  <input
                    type="checkbox"
                    checked={selectedPlaylistIds.includes(playlist.id)}
                    onChange={(e) => {
                      setSelectedPlaylistIds((current) => (
                        e.target.checked
                          ? [...current, playlist.id]
                          : current.filter((id) => id !== playlist.id)
                      ));
                    }}
                    className="w-4 h-4"
                  />
                  <span className="text-sm text-[rgb(var(--color-text-primary))]">{playlist.title}</span>
                </label>
              ))}
            </div>
          </div>
        )}

        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">Language</label>
          <select
            value={language}
            onChange={(e) => setLanguage(e.target.value)}
            className="w-full px-4 py-2 bg-[rgb(var(--color-surface))] border border-[rgb(var(--color-border))] rounded-lg text-sm"
          >
            <option value="en">English</option>
            <option value="es">Spanish</option>
            <option value="fr">French</option>
            <option value="de">German</option>
            <option value="pt">Portuguese</option>
            <option value="hi">Hindi</option>
            <option value="ja">Japanese</option>
            <option value="zh">Chinese</option>
            <option value="ar">Arabic</option>
            <option value="ru">Russian</option>
            <option value="ko">Korean</option>
            <option value="it">Italian</option>
          </select>
        </div>

        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">License</label>
          <select
            value={license}
            onChange={(e) => setLicense(e.target.value)}
            className="w-full px-4 py-2 bg-[rgb(var(--color-surface))] border border-[rgb(var(--color-border))] rounded-lg text-sm"
          >
            <option value="standard">Standard License</option>
            <option value="creative_commons">Creative Commons - Attribution</option>
          </select>
        </div>

        <div>
          <label className="block text-sm font-medium text-[rgb(var(--color-text-primary))] mb-2">
            Blocked countries
          </label>
          <input
            type="text"
            value={blockedRegionInput}
            onChange={(e) => setBlockedRegionInput(e.target.value.toUpperCase())}
            placeholder="US, GB"
            className="w-full px-4 py-2 bg-[rgb(var(--color-surface))] border border-[rgb(var(--color-border))] rounded-lg text-sm"
          />
        </div>

        <div>
          <label className="flex items-center gap-3 cursor-pointer mb-2">
            <input
              type="checkbox"
              checked={scheduleEnabled}
              onChange={(e) => {
                setScheduleEnabled(e.target.checked);
                if (!e.target.checked) {
                  setScheduledAt('');
                  setIsPremiere(false);
                }
              }}
              className="w-4 h-4"
            />
            <div>
              <span className="text-sm font-medium text-[rgb(var(--color-text-primary))]">Schedule</span>
              <p className="text-xs text-[rgb(var(--color-text-secondary))]">Publish at a future time</p>
            </div>
          </label>
          {scheduleEnabled && (
            <div className="space-y-3">
              <input
                type="datetime-local"
                value={scheduledAt}
                onChange={(e) => setScheduledAt(e.target.value)}
                min={localDateTimeValue(new Date())}
                className="w-full px-4 py-2 bg-[rgb(var(--color-surface))] border border-[rgb(var(--color-border))] rounded-lg text-sm text-[rgb(var(--color-text-primary))] focus:border-[rgb(var(--color-primary))] outline-none"
              />
              <label className="flex items-center gap-3 cursor-pointer">
                <input
                  type="checkbox"
                  checked={isPremiere}
                  onChange={(e) => setIsPremiere(e.target.checked)}
                  className="w-4 h-4"
                />
                <span className="text-sm text-[rgb(var(--color-text-primary))]">Set as Premiere</span>
              </label>
            </div>
          )}
        </div>

        {/* Error Message */}
        {error && (
          <div className="p-4 bg-red-500/10 border border-red-500 rounded-lg text-sm text-red-500">
            {error}
          </div>
        )}

        {/* Moderation warning (video still publishes, but is queued for admin review) */}
        {moderationWarning && !error && (
          <div className="flex items-start gap-3 p-4 bg-yellow-500/10 border border-yellow-500/40 rounded-lg text-sm text-yellow-600 dark:text-yellow-400">
            <ShieldAlert size={18} className="flex-shrink-0 mt-0.5" />
            <div>
              <p className="font-medium mb-1">This video will publish but has been flagged for review</p>
              {moderationWarning.reasons.length > 0 && (
                <p className="text-[13px] opacity-90">{moderationWarning.reasons.join(', ')}</p>
              )}
            </div>
          </div>
        )}

        {/* Upload Progress */}
        {isUploading && (
          <div>
            <div className="flex items-center justify-between mb-2">
              <span className="text-sm text-[rgb(var(--color-text-primary))]">
                Uploading...
              </span>
              <span className="text-sm font-medium text-[rgb(var(--color-primary))]">
                {uploadProgress}%
              </span>
            </div>
            <div className="h-2 bg-[rgb(var(--color-surface))] rounded-full overflow-hidden">
              <div
                className="h-full bg-[rgb(var(--color-primary))] transition-all duration-300"
                style={{ width: `${uploadProgress}%` }}
              />
            </div>
          </div>
        )}

        {/* Submit Button */}
        <button
          type="submit"
          disabled={isUploading || isCheckingModeration || !videoFile || !title}
          className="w-full py-3 bg-[rgb(var(--color-primary))] text-white font-medium rounded-lg hover:bg-[rgb(var(--color-primary-hover))] disabled:opacity-50 disabled:cursor-not-allowed transition-colors"
        >
          {isUploading ? 'Uploading...' : isCheckingModeration ? 'Checking content…' : 'Upload Video'}
        </button>
      </form>
    </div>
  );
};

export default UploadPage;

