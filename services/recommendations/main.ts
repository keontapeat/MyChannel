import express, {type Request, type Response} from 'express';
import cors from 'cors';
import {createClient as createRedisClient, type RedisClientType} from 'redis';
import {createClient} from '@supabase/supabase-js';
import rateLimit from 'express-rate-limit';
import admin from 'firebase-admin';
import jwt, {type JwtPayload} from 'jsonwebtoken';

if (!admin.apps.length) admin.initializeApp();
if (!process.env.SUPABASE_URL || !process.env.SUPABASE_SERVICE_KEY) {
  throw new Error('Missing SUPABASE_URL or SUPABASE_SERVICE_KEY');
}

// ---------------------------------------------------------------------------
// Redis cache — gracefully degrades if unavailable (cold start, no REDIS_URL)
// ---------------------------------------------------------------------------
let redisClient: RedisClientType | null = null;
let redisReady = false;

async function initRedis(): Promise<void> {
  if (!process.env.REDIS_URL) return;
  try {
    redisClient = createRedisClient({
      url: process.env.REDIS_URL,
      socket: {
        reconnectStrategy: (retries) => (retries > 6 ? false : Math.min(retries * 150, 3000)),
      },
    }) as RedisClientType;
    redisClient.on('error', (err) => console.error('[Redis] error', err.message));
    redisClient.on('ready', () => { redisReady = true; });
    redisClient.on('end', () => { redisReady = false; });
    await redisClient.connect();
    redisReady = true;
    console.log('✅ [Redis] connected');
  } catch (err) {
    console.warn('[Redis] unavailable — running without cache:', (err as Error).message);
  }
}

async function cacheGet<T>(key: string): Promise<T | null> {
  if (!redisReady || !redisClient) return null;
  try {
    const raw = await redisClient.get(key);
    return raw ? (JSON.parse(raw) as T) : null;
  } catch { return null; }
}

async function cacheSet(key: string, value: unknown, ttlSeconds: number): Promise<void> {
  if (!redisReady || !redisClient) return;
  try {
    await redisClient.setEx(key, ttlSeconds, JSON.stringify(value));
  } catch { /* non-fatal */ }
}

async function cacheDel(pattern: string): Promise<void> {
  if (!redisReady || !redisClient) return;
  try {
    const keys = await redisClient.keys(pattern);
    if (keys.length) await redisClient.del(keys);
  } catch { /* non-fatal */ }
}

initRedis().catch(console.error);

const app = express();
const supabase = createClient(
  process.env.SUPABASE_URL,
  process.env.SUPABASE_SERVICE_KEY,
);
const JWT_SECRET = process.env.JWT_SECRET || '';
const REQUIRE_APP_CHECK = process.env.REQUIRE_APP_CHECK !== 'false';

type AuthenticatedUser = {userId: string};
type CreatorRow = {
  id: string;
  username: string;
  display_name: string;
  avatar_url: string;
  verified: boolean;
  subscriber_count: number;
};
type VideoRow = {
  id: string;
  title: string;
  description: string;
  thumbnail_url: string;
  duration: number;
  view_count: number;
  like_count: number;
  comment_count: number;
  created_at: string;
  published_at: string | null;
  category?: string;
  tags?: string[];
  users: CreatorRow;
};

type ViewerPolicyContext = {
  userId: string | null;
  isAdult: boolean;
  region: string | null;
  hiddenVideoIds: Set<string>;
  hiddenCreatorIds: Set<string>;
  watchedVideoIds: Set<string>;
};

type OptionalAuthentication = {
  accepted: boolean;
  user: AuthenticatedUser | null;
};

const POLICY_READ_BATCH_SIZE = 100;
const MAX_USER_POLICY_SIGNALS = 500;
const PUBLICATION_STATES = new Set(['public', 'published', 'ready']);
const READY_PROCESSING_STATES = new Set(['ready', 'complete', 'completed', 'published']);
const PUBLISHABLE_MODERATION_STATES = new Set(['approved', 'cleared', 'ready', 'published']);

function normalizedString(value: unknown): string {
  return typeof value === 'string' ? value.trim() : '';
}

function normalizeRegion(value: unknown): string | null {
  const region = normalizedString(value).toUpperCase();
  return /^[A-Z0-9-]{2,16}$/.test(region) ? region : null;
}

function normalizedRegionList(value: unknown): string[] {
  if (!Array.isArray(value)) return [];
  return value
    .map(normalizeRegion)
    .filter((region): region is string => region !== null)
    .slice(0, 250);
}

function regionListContains(regions: string[], viewerRegion: string): boolean {
  const country = viewerRegion.split('-', 1)[0];
  return regions.includes(viewerRegion) || regions.includes(country);
}

async function loadViewerPolicy(user: AuthenticatedUser | null): Promise<ViewerPolicyContext> {
  const emptyContext: ViewerPolicyContext = {
    userId: null,
    isAdult: false,
    region: null,
    hiddenVideoIds: new Set(),
    hiddenCreatorIds: new Set(),
    watchedVideoIds: new Set(),
  };
  if (!user) return emptyContext;

  const userRef = admin.firestore().collection('users').doc(user.userId);
  const [profileSnapshot, feedbackSnapshot, historySnapshot] = await Promise.all([
    userRef.get(),
    userRef.collection('notInterested').limit(MAX_USER_POLICY_SIGNALS).get(),
    userRef.collection('watchHistory').limit(MAX_USER_POLICY_SIGNALS).get(),
  ]);
  const profile = profileSnapshot.data() ?? {};
  const explicitAge = Number(profile.age);
  const ageIsValid = !Number.isFinite(explicitAge) || explicitAge >= 18;
  const hiddenVideoIds = new Set<string>();
  const hiddenCreatorIds = new Set<string>();
  const watchedVideoIds = new Set<string>();

  for (const document of feedbackSnapshot.docs) {
    const signal = document.data();
    const videoId = normalizedString(signal.videoId);
    const creatorId = normalizedString(signal.channelId || signal.creatorId);
    if (videoId) hiddenVideoIds.add(videoId);
    if (creatorId) hiddenCreatorIds.add(creatorId);
  }
  for (const document of historySnapshot.docs) {
    const videoId = normalizedString(document.data().videoId) || document.id;
    if (videoId) watchedVideoIds.add(videoId);
  }

  return {
    userId: user.userId,
    isAdult: (profile.isAgeVerified === true || profile.ageVerified === true) && ageIsValid,
    region: normalizeRegion(profile.region || profile.countryCode || profile.country),
    hiddenVideoIds,
    hiddenCreatorIds,
    watchedVideoIds,
  };
}

async function loadVideoPolicies(
  videoIds: string[],
): Promise<Map<string, admin.firestore.DocumentData>> {
  const validIds = Array.from(new Set(videoIds.filter(
    videoId => /^[A-Za-z0-9_-]{1,128}$/.test(videoId),
  )));
  const policies = new Map<string, admin.firestore.DocumentData>();
  const database = admin.firestore();

  for (let index = 0; index < validIds.length; index += POLICY_READ_BATCH_SIZE) {
    const batchIds = validIds.slice(index, index + POLICY_READ_BATCH_SIZE);
    const references = batchIds.map(videoId => database.collection('videos').doc(videoId));
    const snapshots = await database.getAll(...references);
    for (const snapshot of snapshots) {
      if (snapshot.exists) policies.set(snapshot.id, snapshot.data() ?? {});
    }
  }
  return policies;
}

function isVideoPolicyEligible(
  videoId: string,
  servingCreatorId: string,
  policy: admin.firestore.DocumentData | undefined,
  viewer: ViewerPolicyContext,
  excludeWatched: boolean,
): boolean {
  // Firestore is canonical. A stale Supabase row without a canonical document
  // cannot be served because its visibility and safety state cannot be proven.
  if (!policy) return false;

  const canonicalCreatorId = normalizedString(
    policy.creatorId || policy.userId || policy.channelId,
  );
  if (viewer.hiddenVideoIds.has(videoId)) return false;
  if (excludeWatched && viewer.watchedVideoIds.has(videoId)) return false;
  if (viewer.hiddenCreatorIds.has(servingCreatorId) ||
      (canonicalCreatorId && viewer.hiddenCreatorIds.has(canonicalCreatorId))) {
    return false;
  }

  const publicationState = normalizedString(policy.visibility || policy.status).toLowerCase();
  if (policy.isPublic === false ||
      (policy.isPublic !== true && !PUBLICATION_STATES.has(publicationState)) ||
      (publicationState && !PUBLICATION_STATES.has(publicationState))) {
    return false;
  }

  const processingState = normalizedString(policy.processingStatus).toLowerCase();
  if (processingState && !READY_PROCESSING_STATES.has(processingState)) return false;

  const moderationState = normalizedString(policy.moderationStatus).toLowerCase();
  if (moderationState && !PUBLISHABLE_MODERATION_STATES.has(moderationState)) return false;
  if (policy.ageRestricted === true && !viewer.isAdult) return false;

  const blockedRegions = normalizedRegionList(policy.blockedRegions);
  if (blockedRegions.length > 0 &&
      (!viewer.region || regionListContains(blockedRegions, viewer.region))) {
    return false;
  }
  const allowedRegions = normalizedRegionList(policy.allowedRegions);
  if (allowedRegions.length > 0 &&
      (!viewer.region || !regionListContains(allowedRegions, viewer.region))) {
    return false;
  }

  return true;
}

async function filterRecommendationCandidates(
  videos: VideoRow[],
  viewer: ViewerPolicyContext,
  excludeWatched: boolean,
): Promise<VideoRow[]> {
  const uniqueVideos = videos.filter((video, index, all) =>
    index === all.findIndex(candidate => candidate.id === video.id),
  );
  const policies = await loadVideoPolicies(uniqueVideos.map(video => video.id));
  return uniqueVideos.filter(video => isVideoPolicyEligible(
    video.id,
    normalizedString(video.users?.id),
    policies.get(video.id),
    viewer,
    excludeWatched,
  ));
}

async function optionalAuthenticatedUser(
  req: Request,
  res: Response,
): Promise<OptionalAuthentication> {
  if (!req.headers.authorization) return {accepted: true, user: null};
  const user = await authenticate(req.headers.authorization);
  if (!user) {
    res.status(401).json({error: 'Unauthorized'});
    return {accepted: false, user: null};
  }
  return {accepted: true, user};
}

function normalizeVideo(value: unknown): VideoRow {
  const row = value as Omit<VideoRow, 'users'> & {users: CreatorRow | CreatorRow[]};
  return {...row, users: Array.isArray(row.users) ? row.users[0] : row.users};
}

async function authenticate(header: string | undefined): Promise<AuthenticatedUser | null> {
  if (!header?.startsWith('Bearer ')) return null;
  const token = header.slice(7).trim();
  if (!token) return null;
  try {
    const decoded = await admin.auth().verifyIdToken(token);
    return {userId: decoded.uid};
  } catch {}
  if (!JWT_SECRET) return null;
  try {
    const decoded = jwt.verify(token, JWT_SECRET) as JwtPayload;
    const userId = String(decoded.uid || decoded.userId || decoded.sub || '').trim();
    return userId ? {userId} : null;
  } catch {
    return null;
  }
}

async function requireUser(req: Request, res: Response): Promise<AuthenticatedUser | null> {
  const user = await authenticate(req.headers.authorization);
  if (!user) res.status(401).json({error: 'Unauthorized'});
  return user;
}

function parseLimit(value: unknown, fallback: number, maximum: number): number {
  const parsed = Number(value);
  return Number.isInteger(parsed) && parsed > 0 ? Math.min(parsed, maximum) : fallback;
}

function cleanVideoId(value: unknown): string {
  const videoId = String(value || '');
  if (!/^[A-Za-z0-9_-]{1,128}$/.test(videoId)) throw new Error('Invalid video ID');
  return videoId;
}

function diversifyCreators(videos: VideoRow[], limit: number): VideoRow[] {
  const buckets = new Map<string, VideoRow[]>();
  for (const video of videos) {
    const creatorId = video.users?.id || `unknown:${video.id}`;
    const bucket = buckets.get(creatorId) ?? [];
    if (bucket.length < 3) bucket.push(video);
    buckets.set(creatorId, bucket);
  }

  const result: VideoRow[] = [];
  while (result.length < limit) {
    let added = false;
    for (const bucket of buckets.values()) {
      const video = bucket.shift();
      if (!video) continue;
      result.push(video);
      added = true;
      if (result.length === limit) break;
    }
    if (!added) break;
  }
  return result;
}

app.use(cors({
  origin: process.env.CORS_ORIGIN || 'https://mychannel.live',
  methods: ['GET', 'OPTIONS'],
  allowedHeaders: ['Content-Type', 'Authorization', 'X-Firebase-AppCheck'],
}));
app.use(express.json({limit: '16kb'}));
app.use(rateLimit({
  windowMs: 60_000,
  limit: 120,
  standardHeaders: true,
  legacyHeaders: false,
  message: {error: 'Too many requests, please try again later'},
}));
app.use('/v1/recommendations', async (req, res, next) => {
  if (!REQUIRE_APP_CHECK) return next();
  const bearer = req.headers.authorization?.startsWith('Bearer ')
    ? req.headers.authorization.slice(7).trim()
    : '';
  if (bearer && JWT_SECRET) {
    try {
      jwt.verify(bearer, JWT_SECRET);
      return next();
    } catch {}
  }
  const appCheckToken = req.header('x-firebase-appcheck');
  if (!appCheckToken) return res.status(401).json({error: 'App Check required'});
  try {
    await admin.appCheck().verifyToken(appCheckToken);
    return next();
  } catch {
    return res.status(401).json({error: 'Invalid App Check token'});
  }
});

// Health check
app.get('/health', (req, res) => {
  res.json({ status: 'ok', service: 'recommendations', timestamp: new Date().toISOString() });
});

// MARK: - Recommendation Algorithms

// Simple content-based filtering
async function getContentBasedRecommendations(userId: string, limit: number = 10) {
  try {
    // Get user's watch history and liked videos
    const { data: userHistory } = await supabase
      .from('watch_history')
      .select(`
        video_id,
        videos!inner(
          id, category, tags, creator:user_id
        )
      `)
      .eq('user_id', userId)
      .order('last_watched_at', { ascending: false })
      .limit(50);

    if (!userHistory || userHistory.length === 0) {
      return getPopularVideos(limit);
    }

    // Extract user preferences
    const categoryPreferences = new Map<string, number>();
    const tagPreferences = new Map<string, number>();
    const creatorPreferences = new Map<string, number>();

    userHistory.forEach(item => {
      const relation = item.videos;
      const video = Array.isArray(relation) ? relation[0] : relation;
      if (!video) return;

      if (video.category) {
        categoryPreferences.set(
          video.category,
          (categoryPreferences.get(video.category) || 0) + 1,
        );
      }

      if (Array.isArray(video.tags)) {
        video.tags.forEach((tag: string) => {
          tagPreferences.set(tag, (tagPreferences.get(tag) || 0) + 1);
        });
      }

      if (video.creator) {
        creatorPreferences.set(
          video.creator,
          (creatorPreferences.get(video.creator) || 0) + 1,
        );
      }
    });

    // Get top preferences
    const topCategories = Array.from(categoryPreferences.entries())
      .sort((a, b) => b[1] - a[1])
      .slice(0, 3)
      .map(entry => entry[0]);

    const topTags = Array.from(tagPreferences.entries())
      .sort((a, b) => b[1] - a[1])
      .slice(0, 10)
      .map(entry => entry[0]);

    const topCreators = Array.from(creatorPreferences.entries())
      .sort((a, b) => b[1] - a[1])
      .slice(0, 5)
      .map(entry => entry[0]);

    // Find similar videos
    const watchedVideoIds = userHistory.map(item => item.video_id);
    
    let query = supabase
      .from('videos')
      .select(`
        id, title, description, thumbnail_url, duration, view_count, 
        like_count, comment_count, created_at, published_at, category, tags,
        users!inner(
          id, username, display_name, avatar_url, verified, subscriber_count
        )
      `)
      .eq('status', 'ready')
      .eq('visibility', 'public')
      .not('id', 'in', `(${watchedVideoIds.join(',')})`) // Exclude watched videos
      .order('view_count', { ascending: false })
      .limit(limit * 3); // Get more to filter and rank

    const {data: candidateVideos, error: candidateError} = await query;
    if (candidateError) throw candidateError;

    const normalizedCandidates = (candidateVideos ?? []).map(normalizeVideo);

    // Score videos based on user preferences
    const scoredVideos = normalizedCandidates.map(video => {
      let score = 0;
      
      // Category match
      if (video.category && topCategories.includes(video.category)) {
        score += 10;
      }
      
      // Tag matches
      if (video.tags && Array.isArray(video.tags)) {
        const tagMatches = video.tags.filter(tag => topTags.includes(tag)).length;
        score += tagMatches * 2;
      }
      
      // Creator match
      if (topCreators.includes(video.users.id)) {
        score += 15;
      }
      
      // Popularity boost
      score += Math.log10(video.view_count + 1);
      
      // Recency boost
      const publishedAt = new Date(video.published_at || video.created_at);
      const daysSincePublished = (Date.now() - publishedAt.getTime()) / (1000 * 60 * 60 * 24);
      if (daysSincePublished < 7) {
        score += 5;
      } else if (daysSincePublished < 30) {
        score += 2;
      }

      return { ...video, score };
    });

    // Sort by score and return top results
    return scoredVideos
      .sort((a, b) => b.score - a.score)
      .slice(0, limit)
      .map(({ score, ...video }) => video);

  } catch (error) {
    console.error('Content-based recommendation error:', error);
    return getPopularVideos(limit);
  }
}

// Collaborative filtering (simplified user-based)
async function getCollaborativeRecommendations(userId: string, limit: number = 10) {
  try {
    // Get users with similar viewing patterns
    const { data: userHistory } = await supabase
      .from('watch_history')
      .select('video_id')
      .eq('user_id', userId)
      .limit(100);

    if (!userHistory || userHistory.length === 0) {
      return getPopularVideos(limit);
    }

    const userVideoIds = userHistory.map(item => item.video_id);

    // Find users who watched similar videos
    const { data: similarUsers } = await supabase
      .from('watch_history')
      .select('user_id, video_id')
      .in('video_id', userVideoIds)
      .neq('user_id', userId);

    if (!similarUsers || similarUsers.length === 0) {
      return getPopularVideos(limit);
    }

    // Calculate user similarity scores
    const userSimilarity = new Map<string, number>();
    
    similarUsers.forEach(item => {
      const similarUserId = item.user_id;
      userSimilarity.set(
        similarUserId, 
        (userSimilarity.get(similarUserId) || 0) + 1
      );
    });

    // Get top similar users
    const topSimilarUsers = Array.from(userSimilarity.entries())
      .sort((a, b) => b[1] - a[1])
      .slice(0, 20)
      .map(entry => entry[0]);

    // Get videos watched by similar users that current user hasn't watched
    const { data: recommendations } = await supabase
      .from('watch_history')
      .select(`
        video_id,
        videos!inner(
          id, title, description, thumbnail_url, duration, view_count, 
          like_count, comment_count, created_at, published_at,
          users!inner(
            id, username, display_name, avatar_url, verified, subscriber_count
          )
        )
      `)
      .in('user_id', topSimilarUsers)
      .not('video_id', 'in', `(${userVideoIds.join(',')})`)
      .eq('videos.status', 'ready')
      .eq('videos.visibility', 'public')
      .order('videos.view_count', { ascending: false })
      .limit(limit);

    return (recommendations ?? [])
      .map(item => Array.isArray(item.videos) ? item.videos[0] : item.videos)
      .filter(Boolean)
      .map(normalizeVideo);

  } catch (error) {
    console.error('Collaborative filtering error:', error);
    return getPopularVideos(limit);
  }
}

// Get popular videos as fallback
async function getPopularVideos(limit: number = 10): Promise<VideoRow[]> {
  const {data: videos, error} = await supabase
    .from('videos')
    .select(`
      id, title, description, thumbnail_url, duration, view_count, 
      like_count, comment_count, created_at, published_at,
      users!inner(
        id, username, display_name, avatar_url, verified, subscriber_count
      )
    `)
    .eq('status', 'ready')
    .eq('visibility', 'public')
    .order('view_count', { ascending: false })
    .limit(limit);

  if (error) throw error;
  return (videos ?? []).map(normalizeVideo);
}

// ---------------------------------------------------------------------------
// Trending score: Hacker News gravity formula with engagement boost.
// score = (views + like_weight * likes) / (age_hours + 2)^gravity
// A video published today with 50k views beats one from 3 years ago with 1M.
// ---------------------------------------------------------------------------
const TRENDING_GRAVITY = 1.5;
const TRENDING_LIKE_WEIGHT = 5; // likes count 5× more than views toward trending

function trendingScore(video: VideoRow): number {
  const publishedAt = new Date(video.published_at || video.created_at);
  const ageHours = Math.max(0, (Date.now() - publishedAt.getTime()) / 3_600_000);
  const engagement = (video.view_count ?? 0) + TRENDING_LIKE_WEIGHT * (video.like_count ?? 0);
  return engagement / Math.pow(ageHours + 2, TRENDING_GRAVITY);
}

// Get trending videos — fetch a large candidate window, score with time-decay, sort.
async function getTrendingVideos(
  limit: number = 10,
  timeframe: 'day' | 'week' | 'month' = 'week',
): Promise<VideoRow[]> {
  const now = new Date();
  const msPerDay = 86_400_000;
  const windowMs = timeframe === 'day' ? msPerDay : timeframe === 'week' ? 7 * msPerDay : 30 * msPerDay;
  // Pull 2× the window for older long-tail content that might still be surfacing
  const candidateCutoff = new Date(now.getTime() - windowMs * 2).toISOString();

  const {data: videos, error} = await supabase
    .from('videos')
    .select(`
      id, title, description, thumbnail_url, duration, view_count,
      like_count, comment_count, created_at, published_at,
      users!inner(
        id, username, display_name, avatar_url, verified, subscriber_count
      )
    `)
    .eq('status', 'ready')
    .eq('visibility', 'public')
    .gte('published_at', candidateCutoff)
    // Pull enough candidates to rank after score-sort
    .limit(limit * 6);

  if (error) throw error;
  const rows = (videos ?? []).map(normalizeVideo);

  // Score, sort by gravity-decayed score, return top N
  return rows
    .map((v) => ({v, score: trendingScore(v)}))
    .sort((a, b) => b.score - a.score)
    .slice(0, limit)
    .map(({v}) => v);
}

// MARK: - API Endpoints

function formatVideos(videos: VideoRow[]) {
  return videos.map(video => ({
    id: video.id,
    title: video.title,
    description: video.description,
    thumbnailUrl: video.thumbnail_url,
    duration: video.duration,
    viewCount: video.view_count,
    likeCount: video.like_count,
    commentCount: video.comment_count,
    publishedAt: video.published_at,
    createdAt: video.created_at,
    creator: {
      id: video.users.id,
      username: video.users.username,
      displayName: video.users.display_name,
      avatarUrl: video.users.avatar_url,
      verified: video.users.verified,
      subscriberCount: video.users.subscriber_count,
    },
  }));
}

// ---------------------------------------------------------------------------
// Personal recommendations — serve from pre-computed Redis cache when available,
// fall back to real-time hybrid on cache miss.
// ---------------------------------------------------------------------------
app.get('/v1/recommendations/personal', async (req, res) => {
  try {
    const user = await requireUser(req, res);
    if (!user) return;
    const userId = user.userId;
    const limit = parseLimit(req.query.limit, 20, 50);
    const algorithm = String(req.query.algorithm || 'hybrid');
    if (!['content', 'collaborative', 'hybrid'].includes(algorithm)) {
      return res.status(400).json({error: 'Invalid algorithm'});
    }

    // Try pre-computed cache first (populated by /v1/recommendations/precompute)
    const cacheKey = `rec:personal:${userId}:${algorithm}:${limit}`;
    const cached = await cacheGet<ReturnType<typeof formatVideos>>(cacheKey);
    if (cached) {
      return res.json({videos: cached, algorithm, userId, cached: true});
    }

    // Cache miss — compute live, parallelise content+collab fetches
    const candidateLimit = limit * 3;
    let recommendations: VideoRow[] = [];

    switch (algorithm) {
      case 'content':
        recommendations = await getContentBasedRecommendations(userId, candidateLimit);
        break;
      case 'collaborative':
        recommendations = await getCollaborativeRecommendations(userId, candidateLimit);
        break;
      case 'hybrid':
      default: {
        const [contentRecs, collaborativeRecs] = await Promise.all([
          getContentBasedRecommendations(userId, Math.ceil(candidateLimit * 0.7)),
          getCollaborativeRecommendations(userId, Math.ceil(candidateLimit * 0.3)),
        ]);
        recommendations = [...contentRecs, ...collaborativeRecs];
        break;
      }
    }

    const viewer = await loadViewerPolicy(user);
    recommendations = diversifyCreators(
      await filterRecommendationCandidates(recommendations, viewer, true),
      limit,
    );

    const formatted = formatVideos(recommendations);
    await cacheSet(cacheKey, formatted, 1200); // 20 min — stale is fine for recs

    res.json({videos: formatted, algorithm, userId, cached: false});
  } catch (error) {
    console.error('Personal recommendations error:', error);
    res.status(500).json({error: 'Failed to get recommendations'});
  }
});

// ---------------------------------------------------------------------------
// Trending — cached globally per timeframe for 5 minutes.
// Candidates are user-agnostic; per-viewer policy filter runs after.
// ---------------------------------------------------------------------------
app.get('/v1/recommendations/trending', async (req, res) => {
  try {
    const authentication = await optionalAuthenticatedUser(req, res);
    if (!authentication.accepted) return;
    const limit = parseLimit(req.query.limit, 20, 50);
    const timeframe = String(req.query.timeframe || 'week');
    if (!['day', 'week', 'month'].includes(timeframe)) {
      return res.status(400).json({error: 'Invalid timeframe'});
    }

    const candidateCacheKey = `rec:trending:${timeframe}:${limit * 3}`;
    let candidates = await cacheGet<VideoRow[]>(candidateCacheKey);
    if (!candidates) {
      candidates = await getTrendingVideos(limit * 3, timeframe as 'day' | 'week' | 'month');
      await cacheSet(candidateCacheKey, candidates, 300); // 5 min
    }

    const viewer = await loadViewerPolicy(authentication.user);
    const videos = diversifyCreators(
      await filterRecommendationCandidates(candidates, viewer, false),
      limit,
    );

    res.json({videos: formatVideos(videos), timeframe, algorithm: 'trending'});
  } catch (error) {
    console.error('Trending recommendations error:', error);
    res.status(500).json({error: 'Failed to get trending videos'});
  }
});

// ---------------------------------------------------------------------------
// Similar videos — candidate set cached per video for 30 minutes.
// ---------------------------------------------------------------------------
app.get('/v1/recommendations/similar/:videoId', async (req, res) => {
  try {
    const authentication = await optionalAuthenticatedUser(req, res);
    if (!authentication.accepted) return;
    const videoId = cleanVideoId(req.params.videoId);
    const limit = parseLimit(req.query.limit, 12, 24);
    const viewer = await loadViewerPolicy(authentication.user);

    const {data: currentVideo, error: currentVideoError} = await supabase
      .from('videos')
      .select('category, tags, user_id')
      .eq('id', videoId)
      .single();

    if (currentVideoError || !currentVideo) {
      return res.status(404).json({error: 'Video not found'});
    }

    const category = String(currentVideo.category || '');
    const creatorId = String(currentVideo.user_id || '');
    if (!/^[A-Za-z0-9 _-]{1,64}$/.test(category) ||
        !/^[A-Za-z0-9_-]{1,128}$/.test(creatorId)) {
      return res.status(422).json({error: 'Video recommendation metadata is invalid'});
    }

    const currentPolicy = await loadVideoPolicies([videoId]);
    if (!isVideoPolicyEligible(videoId, creatorId, currentPolicy.get(videoId), viewer, false)) {
      return res.status(404).json({error: 'Video not found'});
    }

    const candidateCacheKey = `rec:similar:${videoId}:candidates`;
    let candidates = await cacheGet<VideoRow[]>(candidateCacheKey);
    if (!candidates) {
      const {data: similarVideos, error: similarError} = await supabase
        .from('videos')
        .select(`
          id, title, description, thumbnail_url, duration, view_count,
          like_count, comment_count, created_at, published_at,
          users!inner(
            id, username, display_name, avatar_url, verified, subscriber_count
          )
        `)
        .eq('status', 'ready')
        .eq('visibility', 'public')
        .neq('id', videoId)
        .or(`category.eq.${category},user_id.eq.${creatorId}`)
        .order('like_count', {ascending: false}) // engagement over raw views
        .limit(limit * 4);

      if (similarError) throw similarError;
      candidates = (similarVideos ?? []).map(normalizeVideo);
      await cacheSet(candidateCacheKey, candidates, 1800); // 30 min
    }

    const recommendations = diversifyCreators(
      await filterRecommendationCandidates(candidates, viewer, authentication.user !== null),
      limit,
    );

    res.json({videos: formatVideos(recommendations), baseVideoId: videoId, algorithm: 'similar'});
  } catch (error) {
    console.error('Similar videos error:', error);
    res.status(500).json({error: 'Failed to get similar videos'});
  }
});

// ---------------------------------------------------------------------------
// Pre-compute — called by Cloud Scheduler every 20 minutes.
// Warms personal recommendation cache for a batch of active user IDs.
// POST /v1/recommendations/precompute
// Body: { userIds: string[], algorithm?: string }
// Auth: service-to-service via x-precompute-secret header OR admin custom claim.
// ---------------------------------------------------------------------------
app.post('/v1/recommendations/precompute', async (req, res) => {
  try {
    // Service-to-service secret OR admin-claim user
    const isServiceCall = !!process.env.PRECOMPUTE_SECRET &&
      req.headers['x-precompute-secret'] === process.env.PRECOMPUTE_SECRET;

    if (!isServiceCall) {
      const user = await requireUser(req, res);
      if (!user) return;
      const userRecord = await admin.auth().getUser(user.userId).catch(() => null);
      const claims = userRecord?.customClaims as Record<string, unknown> | undefined;
      if (claims?.admin !== true) return res.status(403).json({error: 'Forbidden'});
    }

    const rawIds = req.body?.userIds;
    if (!Array.isArray(rawIds) || rawIds.length === 0) {
      return res.status(400).json({error: 'userIds array required'});
    }
    const userIds: string[] = rawIds
      .filter((id) => typeof id === 'string' && /^[A-Za-z0-9_-]{1,128}$/.test(id))
      .slice(0, 500);

    const algorithm = String(req.body?.algorithm || 'hybrid');
    if (!['content', 'collaborative', 'hybrid'].includes(algorithm)) {
      return res.status(400).json({error: 'Invalid algorithm'});
    }

    const limit = 20;
    let warmed = 0;
    let skipped = 0;

    for (const userId of userIds) {
      const cacheKey = `rec:personal:${userId}:${algorithm}:${limit}`;
      const existing = await cacheGet(cacheKey);
      if (existing) { skipped++; continue; }

      try {
        let recommendations: VideoRow[] = [];
        const candidateLimit = limit * 3;

        if (algorithm === 'hybrid') {
          const [contentRecs, collaborativeRecs] = await Promise.all([
            getContentBasedRecommendations(userId, Math.ceil(candidateLimit * 0.7)),
            getCollaborativeRecommendations(userId, Math.ceil(candidateLimit * 0.3)),
          ]);
          recommendations = [...contentRecs, ...collaborativeRecs];
        } else if (algorithm === 'content') {
          recommendations = await getContentBasedRecommendations(userId, candidateLimit);
        } else {
          recommendations = await getCollaborativeRecommendations(userId, candidateLimit);
        }

        const viewer = await loadViewerPolicy({userId});
        recommendations = diversifyCreators(
          await filterRecommendationCandidates(recommendations, viewer, true),
          limit,
        );
        await cacheSet(cacheKey, formatVideos(recommendations), 1200);
        warmed++;
      } catch (err) {
        console.error(`[precompute] failed for ${userId}:`, (err as Error).message);
      }
    }

    res.json({warmed, skipped, total: userIds.length});
  } catch (error) {
    console.error('Precompute error:', error);
    res.status(500).json({error: 'Precompute failed'});
  }
});

// ---------------------------------------------------------------------------
// Cache invalidation — call when video visibility/moderation state changes.
// POST /v1/recommendations/cache/invalidate
// Body: { videoId?: string, type?: 'trending' | 'similar' | 'all' }
// ---------------------------------------------------------------------------
app.post('/v1/recommendations/cache/invalidate', async (req, res) => {
  try {
    const user = await requireUser(req, res);
    if (!user) return;
    const userRecord = await admin.auth().getUser(user.userId).catch(() => null);
    const claims = userRecord?.customClaims as Record<string, unknown> | undefined;
    const isService = !!process.env.PRECOMPUTE_SECRET &&
      req.headers['x-precompute-secret'] === process.env.PRECOMPUTE_SECRET;
    if (!isService && claims?.admin !== true) {
      return res.status(403).json({error: 'Forbidden'});
    }

    const type = String(req.body?.type || 'similar');
    const videoId = req.body?.videoId ? cleanVideoId(req.body.videoId) : null;

    if (type === 'trending' || type === 'all') await cacheDel('rec:trending:*');
    if ((type === 'similar' || type === 'all') && videoId) {
      await cacheDel(`rec:similar:${videoId}:*`);
    }

    res.json({invalidated: true, type, videoId});
  } catch (error) {
    console.error('Cache invalidation error:', error);
    res.status(500).json({error: 'Invalidation failed'});
  }
});

const port = process.env.PORT || 8080;
app.listen(port, () => {
  console.log(`🤖 Recommendations service listening on port ${port}`);
});











