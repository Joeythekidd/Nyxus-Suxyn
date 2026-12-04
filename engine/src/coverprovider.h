#pragma once
// image://nyxuscover/<percent-encoded file path>
//
// Album covers at the size they are drawn. Three tiers, generated the first
// time they are asked for and kept on disk:
//
//   160 px  -- every grid tile (songs, albums, artists, genres, the queue)
//   512 px  -- Now Playing and other large views
//   original -- anything bigger than 512 px on screen
//
// A 1200 px hi-res cover decoded for a 150 px tile costs ~64x the pixels and
// is then shrunk on the GPU with plain bilinear filtering, which aliases. Here
// it is shrunk once, on a worker thread, with a proper smoothing filter, and
// the result is drawn 1:1. Scrolling a grid reads small JPEGs off disk.
//
// Cache: $XDG_CACHE_HOME/nyxus/media-art-sized/<tier>/<sha1(path|mtime|size)>.jpg
// It is derived data only: deleting it costs a re-generate, nothing else.
#include <QQuickAsyncImageProvider>
#include <QThreadPool>

class CoverProvider : public QQuickAsyncImageProvider {
public:
    CoverProvider();
    QQuickImageResponse *requestImageResponse(const QString &id, const QSize &requestedSize) override;
    // Exposed for tests / the bench: which tier serves a requested edge.
    static int tierFor(int edge);
    static QString cacheRoot();
private:
    QThreadPool m_pool;
};
