/// Encoded bytes, retained decoded images and optional disk pages have separate
/// budgets. These are cache limits, not a promise about total process memory.
enum ReaderCachePreset { compact, balanced, large }

class ReaderCacheBudget {
  const ReaderCacheBudget({
    required this.memoryBytes,
    required this.bitmapBytes,
    required this.diskBytes,
  });

  static const mebibyte = 1024 * 1024;
  final int memoryBytes;
  final int bitmapBytes;
  final int diskBytes;

  factory ReaderCacheBudget.forPreset(ReaderCachePreset preset) =>
      switch (preset) {
        ReaderCachePreset.compact => const ReaderCacheBudget(
          memoryBytes: 32 * mebibyte,
          bitmapBytes: 64 * mebibyte,
          diskBytes: 128 * mebibyte,
        ),
        ReaderCachePreset.balanced => const ReaderCacheBudget(
          memoryBytes: 64 * mebibyte,
          bitmapBytes: 128 * mebibyte,
          diskBytes: 512 * mebibyte,
        ),
        ReaderCachePreset.large => const ReaderCacheBudget(
          memoryBytes: 128 * mebibyte,
          bitmapBytes: 256 * mebibyte,
          diskBytes: 1024 * mebibyte,
        ),
      };
}
