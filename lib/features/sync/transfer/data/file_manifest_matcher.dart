import '../../../../core/database/app_database.dart';
import '../../../files/domain/utils/comic_file_rules.dart';
import '../../data/local/sync_archive_identities.dart';
import '../../domain/entities/manifest.dart';
import '../../domain/sync_exception.dart';
import '../../metadata/data/manifest_builder.dart';
import '../domain/file_sync_service.dart';

/// 清单比对只产生差异。联网取样由调用者提供，任务创建和文件写入留在传输服务。
class FileManifestMatcher {
  FileManifestMatcher(this._db, this._manifestBuilder);

  final AppDatabase _db;
  final ManifestBuilder _manifestBuilder;

  Future<ManifestDiff> compare(
    String comicSyncKey,
    ComicManifest remote, {
    required bool private,
    required bool onlyMissingFiles,
    required bool mergingLibraries,
    required Future<String> Function(FileManifestEntry) sampleRemote,
    required void Function() checkCancelled,
    Map<String, SyncArchiveIdentity>? archiveMatches,
    ManifestLibraryIndex? localIndex,
  }) async {
    checkCancelled();
    if (remote.syncKey != comicSyncKey) throw StateError('对端返回的漫画身份与请求不一致');
    final index =
        localIndex ??
        await _manifestBuilder.libraryIndex(onlyKey: comicSyncKey);
    final source = index.resolve(comicSyncKey);
    final equivalent = index.identicalArchiveSamples[comicSyncKey];
    if (equivalent != null) {
      final archive = remote.chapters.singleOrNull;
      final file = archive?.files.singleOrNull;
      if (archive != null &&
          !archive.isDirectory &&
          file != null &&
          await sampleRemote(file) == equivalent) {
        return ManifestDiff(remoteManifest: remote);
      }
      throw SyncHttpException('「$comicSyncKey」有多个相同的本地副本，对端内容不同，无法选择写入来源', 409);
    }
    final local = source == null
        ? null
        : await _manifestBuilder.manifestForComic(source, withRefs: false);
    checkCancelled();

    // Scanning keeps the archive filename, while system import stores the same
    // bytes under SHA256.cbz with chapter key "0". Verify both files before
    // suppressing transfers in either direction. Shared normal keys still diff.
    if (!private && remote.chapters.length == 1) {
      final chapter = remote.chapters.single;
      final localArchives = local?.chapters ?? const <ChapterManifestEntry>[];
      final file = chapter.files.singleOrNull;
      if (!chapter.isDirectory &&
          file != null &&
          !localArchives.any(
            (c) =>
                c.sortKey == chapter.sortKey &&
                c.files.any((f) => f.name == file.name),
          )) {
        var match = archiveMatches?[comicSyncKey];
        if (archiveMatches == null && file.indexedArchiveDigest != null) {
          final archives = await SyncArchiveIdentities.load(
            _db,
            digest: file.indexedArchiveDigest,
          );
          final candidate = archives.byDigest[file.indexedArchiveDigest];
          if (candidate != null &&
              (candidate.comicKey == comicSyncKey ||
                  !archives.allComicKeys.contains(comicSyncKey))) {
            match = candidate;
          }
        }
        if (match != null && match.size == file.size) {
          final remoteSample = await sampleRemote(file);
          final localSample = await _manifestBuilder.sampleHashPath(match.path);
          checkCancelled();
          if (localSample.hash == remoteSample) {
            return ManifestDiff(
              remoteManifest: remote,
              matchedLocalComicKey: match.comicKey,
            );
          }
        }
      }
    }

    final toDownload = <(ChapterManifestEntry, FileManifestEntry)>[];
    final remoteMissing = <String>[];
    var remoteMissingPages = false;

    // 本地章节索引：sortKey → 章节条目
    final localChapters = {
      for (final chapter in local?.chapters ?? const <ChapterManifestEntry>[])
        chapter.sortKey: chapter,
    };

    for (final remoteChapter in remote.chapters) {
      checkCancelled();
      final localChapter = localChapters[remoteChapter.sortKey];
      final localFiles = {
        for (final file in localChapter?.files ?? const <FileManifestEntry>[])
          file.name: file,
      };
      final remoteNames = {for (final file in remoteChapter.files) file.name};
      if (mergingLibraries && localChapter != null) {
        final differentFormat =
            localChapter.isDirectory != remoteChapter.isDirectory;
        final differentArchive =
            !localChapter.isDirectory &&
            localFiles.isNotEmpty &&
            remoteNames.isNotEmpty &&
            !remoteNames.containsAll(localFiles.keys);
        if (differentFormat || differentArchive) {
          throw SyncHttpException(
            '漫画「${remote.title}」的同名章节「${remoteChapter.title}」来源不一致，无法自动合并',
            409,
          );
        }
      }
      if (localFiles.keys.any(
        (name) =>
            !ComicFileRules.isComicInfoName(name) &&
            !remoteNames.contains(name),
      )) {
        remoteMissingPages = true;
      }
      for (final file in remoteChapter.files) {
        final localFile = localFiles[file.name];
        // Both sides may already have strong indexed archive digests. A
        // disagreement must not be silently skipped merely because sizes
        // match. A full-library merge reports a conflict and retains both
        // originals; a deliberate pull can stage the remote edition.
        final differentDigest =
            !remoteChapter.isDirectory &&
            localFile?.indexedArchiveDigest != null &&
            file.indexedArchiveDigest != null &&
            localFile!.indexedArchiveDigest != file.indexedArchiveDigest &&
            localFile.size == file.size;
        if (differentDigest && mergingLibraries) {
          throw SyncHttpException(
            '漫画「${remote.title}」的同名等长压缩包摘要不同，无法自动合并',
            409,
          );
        }
        if (onlyMissingFiles && localFile != null) continue;
        var need =
            localFile == null || localFile.size != file.size || differentDigest;
        if (!need && remoteChapter.isDirectory) {
          final localMtime = localFile.modifiedAtMs;
          final remoteMtime = file.modifiedAtMs;
          need = localMtime > 0 && remoteMtime > 0 && localMtime != remoteMtime;
        }
        if (need) toDownload.add((remoteChapter, file));
      }
    }

    // Deleted File 检测：本地有而远端没有的章节（默认不删，仅报告）
    if (local != null) {
      final remoteKeys = remote.chapters.map((c) => c.sortKey).toSet();
      for (final chapter in local.chapters) {
        if (!remoteKeys.contains(chapter.sortKey)) {
          remoteMissing.add(chapter.sortKey);
        }
      }
    }

    return ManifestDiff(
      remoteManifest: remote,
      toDownload: toDownload,
      remoteMissing: remoteMissing,
      remoteMissingPages: remoteMissingPages,
    );
  }

  static Map<String, SyncArchiveIdentity> archiveMatches(
    List<RemoteComicEntry> remote,
    SyncArchiveIdentities local,
  ) {
    final remoteKeys = <String>{};
    final repeatedKeys = <String>{};
    final seenDigests = <String>{};
    final repeatedDigests = <String>{};
    for (final entry in remote) {
      if (!remoteKeys.add(entry.syncKey)) repeatedKeys.add(entry.syncKey);
      final digest = entry.archiveDigest;
      if (digest != null && !seenDigests.add(digest)) {
        repeatedDigests.add(digest);
      }
    }
    final matches = <String, SyncArchiveIdentity>{};
    for (final entry in remote) {
      final candidate = local.byDigest[entry.archiveDigest];
      if (entry.private ||
          entry.ambiguous ||
          candidate == null ||
          repeatedKeys.contains(entry.syncKey) ||
          repeatedDigests.contains(entry.archiveDigest)) {
        continue;
      }
      if (candidate.comicKey != entry.syncKey &&
          (local.allComicKeys.contains(entry.syncKey) ||
              remoteKeys.contains(candidate.comicKey))) {
        continue;
      }
      matches[entry.syncKey] = candidate;
    }
    return matches;
  }
}
