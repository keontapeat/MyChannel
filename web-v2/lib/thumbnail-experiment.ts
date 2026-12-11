import { doc, serverTimestamp, setDoc, updateDoc } from 'firebase/firestore';
import { auth, db } from '@/lib/firebase/config';

const impressedVideoIds = new Set<string>();

/** Same 32-bit FNV-1a split the iOS feed uses, so one viewer stays on one image. */
export function assignedThumbnail(
  videoId: string,
  creatorId: string,
  primary: string,
  variantB: string | undefined,
  viewerId: string | null
): { url: string; variant: 'A' | 'B' | null } {
  if (!variantB || variantB === primary || !viewerId || viewerId === creatorId) {
    return { url: primary, variant: null };
  }
  let hash = 2166136261 >>> 0;
  const seed = `${viewerId}:${videoId}`;
  for (let i = 0; i < seed.length; i += 1) {
    hash ^= seed.charCodeAt(i);
    hash = Math.imul(hash, 16777619) >>> 0;
  }
  const useVariantB = hash % 2 === 1;
  return { url: useVariantB ? variantB : primary, variant: useVariantB ? 'B' : 'A' };
}

export function rememberThumbnailVariant(videoId: string, variant: 'A' | 'B') {
  try {
    sessionStorage.setItem(`thumb-variant:${videoId}`, variant);
  } catch {
    // Private browsing can reject session storage. The Firestore signal still counts.
  }
}

export function rememberedThumbnailVariant(videoId: string): 'A' | 'B' | null {
  try {
    const value = sessionStorage.getItem(`thumb-variant:${videoId}`);
    return value === 'A' || value === 'B' ? value : null;
  } catch {
    return null;
  }
}

export async function recordThumbnailImpression(videoId: string, variant: 'A' | 'B') {
  const uid = auth?.currentUser?.uid;
  if (!uid || !db || impressedVideoIds.has(videoId)) return;
  impressedVideoIds.add(videoId);
  rememberThumbnailVariant(videoId, variant);
  try {
    await setDoc(doc(db, 'videos', videoId, 'thumbnailSignals', uid), {
      userId: uid,
      variant,
      createdAt: serverTimestamp(),
    });
  } catch {
    // A second impression for this viewer is ignored.
  }
}

export async function recordThumbnailClick(videoId: string) {
  const uid = auth?.currentUser?.uid;
  if (!uid || !db || !rememberedThumbnailVariant(videoId)) return;
  const ref = doc(db, 'videos', videoId, 'thumbnailSignals', uid);
  const writeClick = () => updateDoc(ref, { clickedAt: serverTimestamp() });
  try {
    await writeClick();
  } catch {
    await new Promise((resolve) => setTimeout(resolve, 500));
    try {
      await writeClick();
    } catch {
      // The impression has not landed, or this click was already stored.
    }
  }
}
