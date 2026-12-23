import 'package:material_ui/material_ui.dart';

class BrowserSpace {
  const BrowserSpace({
    required this.id,
    required this.name,
    required this.iconName,
    required this.accentColorValue,
    required this.sortOrder,
    this.isPrivate = false,
    this.autoArchiveHours = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String name;
  final String iconName;
  final int accentColorValue;
  final int sortOrder;
  final bool isPrivate;
  final int autoArchiveHours; // 0 = off, 24 = 24h, 168 = 7d
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  Color get accentColor => Color(accentColorValue);

  BrowserSpace copyWith({
    String? name,
    String? iconName,
    int? accentColorValue,
    int? sortOrder,
    bool? isPrivate,
    int? autoArchiveHours,
    int? updatedAt,
    int? deletedAt,
  }) {
    return BrowserSpace(
      id: id,
      name: name ?? this.name,
      iconName: iconName ?? this.iconName,
      accentColorValue: accentColorValue ?? this.accentColorValue,
      sortOrder: sortOrder ?? this.sortOrder,
      isPrivate: isPrivate ?? this.isPrivate,
      autoArchiveHours: autoArchiveHours ?? this.autoArchiveHours,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'icon_name': iconName,
        'accent_color': accentColorValue,
        'sort_order': sortOrder,
        'is_private': isPrivate ? 1 : 0,
        'auto_archive_hours': autoArchiveHours,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
      };

  factory BrowserSpace.fromMap(Map<String, Object?> m) => BrowserSpace(
        id: m['id'] as String,
        name: m['name'] as String,
        iconName: m['icon_name'] as String? ?? 'compass',
        accentColorValue: m['accent_color'] as int? ?? 0xFF4F6BFF,
        sortOrder: m['sort_order'] as int? ?? 0,
        isPrivate: (m['is_private'] as int? ?? 0) == 1,
        autoArchiveHours: m['auto_archive_hours'] as int? ?? 0,
        createdAt: m['created_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
        deletedAt: m['deleted_at'] as int?,
      );
}

class BrowserTab {
  const BrowserTab({
    required this.id,
    required this.spaceId,
    this.url = '',
    this.title = 'New Tab',
    this.faviconUrl,
    this.themeColorHex,
    this.bottomColorHex,
    this.snapshotPath,
    this.scrollX = 0,
    this.scrollY = 0,
    this.isPinned = false,
    this.isArchived = false,
    this.isDesktopMode = false,
    this.isPrivate = false,
    this.isLoading = false,
    this.progress = 0.0,
    this.canGoBack = false,
    this.canGoForward = false,
    this.isSecure = true,
    this.blockedCount = 0,
    this.zoomScale = 1.0,
    required this.lastActiveAt,
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String spaceId;
  final String url;
  final String title;
  final String? faviconUrl;
  final String? themeColorHex;
  final String? bottomColorHex;
  final String? snapshotPath;
  final int scrollX;
  final int scrollY;
  final bool isPinned;
  final bool isArchived;
  final bool isDesktopMode;
  final bool isPrivate;
  final bool isLoading;
  final double progress;
  final bool canGoBack;
  final bool canGoForward;
  final bool isSecure;
  final int blockedCount;
  final double zoomScale;
  final int lastActiveAt;
  final int createdAt;
  final int updatedAt;

  bool get isBlank => url.trim().isEmpty || url == 'about:blank' || url == 'marv://newtab';

  BrowserTab copyWith({
    String? spaceId,
    String? url,
    String? title,
    String? faviconUrl,
    bool clearFavicon = false,
    String? themeColorHex,
    bool clearThemeColor = false,
    String? bottomColorHex,
    bool clearBottomColor = false,
    String? snapshotPath,
    int? scrollX,
    int? scrollY,
    bool? isPinned,
    bool? isArchived,
    bool? isDesktopMode,
    bool? isPrivate,
    bool? isLoading,
    double? progress,
    bool? canGoBack,
    bool? canGoForward,
    bool? isSecure,
    int? blockedCount,
    double? zoomScale,
    int? lastActiveAt,
    int? updatedAt,
  }) {
    return BrowserTab(
      id: id,
      spaceId: spaceId ?? this.spaceId,
      url: url ?? this.url,
      title: title ?? this.title,
      faviconUrl: clearFavicon ? null : (faviconUrl ?? this.faviconUrl),
      themeColorHex: clearThemeColor ? null : (themeColorHex ?? this.themeColorHex),
      bottomColorHex:
          clearBottomColor ? null : (bottomColorHex ?? this.bottomColorHex),
      snapshotPath: snapshotPath ?? this.snapshotPath,
      scrollX: scrollX ?? this.scrollX,
      scrollY: scrollY ?? this.scrollY,
      isPinned: isPinned ?? this.isPinned,
      isArchived: isArchived ?? this.isArchived,
      isDesktopMode: isDesktopMode ?? this.isDesktopMode,
      isPrivate: isPrivate ?? this.isPrivate,
      isLoading: isLoading ?? this.isLoading,
      progress: progress ?? this.progress,
      canGoBack: canGoBack ?? this.canGoBack,
      canGoForward: canGoForward ?? this.canGoForward,
      isSecure: isSecure ?? this.isSecure,
      blockedCount: blockedCount ?? this.blockedCount,
      zoomScale: zoomScale ?? this.zoomScale,
      lastActiveAt: lastActiveAt ?? this.lastActiveAt,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toDbMap() => {
        'id': id,
        'space_id': spaceId,
        'url': url,
        'title': title,
        'favicon_url': faviconUrl,
        'theme_color_hex': themeColorHex,
        'snapshot_path': snapshotPath,
        'scroll_x': scrollX,
        'scroll_y': scrollY,
        'is_pinned': isPinned ? 1 : 0,
        'is_archived': isArchived ? 1 : 0,
        'is_desktop_mode': isDesktopMode ? 1 : 0,
        'last_active_at': lastActiveAt,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory BrowserTab.fromDbMap(Map<String, Object?> m) => BrowserTab(
        id: m['id'] as String,
        spaceId: m['space_id'] as String,
        url: m['url'] as String? ?? '',
        title: m['title'] as String? ?? 'New Tab',
        faviconUrl: m['favicon_url'] as String?,
        themeColorHex: m['theme_color_hex'] as String?,
        snapshotPath: m['snapshot_path'] as String?,
        scrollX: m['scroll_x'] as int? ?? 0,
        scrollY: m['scroll_y'] as int? ?? 0,
        isPinned: (m['is_pinned'] as int? ?? 0) == 1,
        isArchived: (m['is_archived'] as int? ?? 0) == 1,
        isDesktopMode: (m['is_desktop_mode'] as int? ?? 0) == 1,
        lastActiveAt: m['last_active_at'] as int? ?? 0,
        createdAt: m['created_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

class BookmarkItem {
  const BookmarkItem({
    required this.id,
    this.spaceId,
    this.parentFolderId,
    required this.title,
    this.url = '',
    this.isFolder = false,
    this.isFavorite = false,
    this.faviconUrl,
    this.sortOrder = 0,
    required this.createdAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String? spaceId;
  final String? parentFolderId;
  final String title;
  final String url;
  final bool isFolder;
  final bool isFavorite;
  final String? faviconUrl;
  final int sortOrder;
  final int createdAt;
  final int updatedAt;
  final int? deletedAt;

  BookmarkItem copyWith({
    String? spaceId,
    String? parentFolderId,
    String? title,
    String? url,
    bool? isFolder,
    bool? isFavorite,
    String? faviconUrl,
    int? sortOrder,
    int? updatedAt,
    int? deletedAt,
  }) {
    return BookmarkItem(
      id: id,
      spaceId: spaceId ?? this.spaceId,
      parentFolderId: parentFolderId ?? this.parentFolderId,
      title: title ?? this.title,
      url: url ?? this.url,
      isFolder: isFolder ?? this.isFolder,
      isFavorite: isFavorite ?? this.isFavorite,
      faviconUrl: faviconUrl ?? this.faviconUrl,
      sortOrder: sortOrder ?? this.sortOrder,
      createdAt: createdAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'space_id': spaceId,
        'parent_folder_id': parentFolderId,
        'title': title,
        'url': url,
        'is_folder': isFolder ? 1 : 0,
        'is_favorite': isFavorite ? 1 : 0,
        'favicon_url': faviconUrl,
        'sort_order': sortOrder,
        'created_at': createdAt,
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
      };

  factory BookmarkItem.fromMap(Map<String, Object?> m) => BookmarkItem(
        id: m['id'] as String,
        spaceId: m['space_id'] as String?,
        parentFolderId: m['parent_folder_id'] as String?,
        title: m['title'] as String? ?? '',
        url: m['url'] as String? ?? '',
        isFolder: (m['is_folder'] as int? ?? 0) == 1,
        isFavorite: (m['is_favorite'] as int? ?? 0) == 1,
        faviconUrl: m['favicon_url'] as String?,
        sortOrder: m['sort_order'] as int? ?? 0,
        createdAt: m['created_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
        deletedAt: m['deleted_at'] as int?,
      );
}

class ReadingListItem {
  const ReadingListItem({
    required this.id,
    required this.url,
    required this.title,
    this.excerpt = '',
    this.faviconUrl,
    this.isRead = false,
    required this.savedAt,
    required this.updatedAt,
    this.deletedAt,
  });

  final String id;
  final String url;
  final String title;
  final String excerpt;
  final String? faviconUrl;
  final bool isRead;
  final int savedAt;
  final int updatedAt;
  final int? deletedAt;

  ReadingListItem copyWith({
    String? title,
    String? excerpt,
    String? faviconUrl,
    bool? isRead,
    int? updatedAt,
    int? deletedAt,
  }) {
    return ReadingListItem(
      id: id,
      url: url,
      title: title ?? this.title,
      excerpt: excerpt ?? this.excerpt,
      faviconUrl: faviconUrl ?? this.faviconUrl,
      isRead: isRead ?? this.isRead,
      savedAt: savedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      deletedAt: deletedAt ?? this.deletedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'url': url,
        'title': title,
        'excerpt': excerpt,
        'favicon_url': faviconUrl,
        'is_read': isRead ? 1 : 0,
        'saved_at': savedAt,
        'updated_at': updatedAt,
        'deleted_at': deletedAt,
      };

  factory ReadingListItem.fromMap(Map<String, Object?> m) => ReadingListItem(
        id: m['id'] as String,
        url: m['url'] as String,
        title: m['title'] as String? ?? '',
        excerpt: m['excerpt'] as String? ?? '',
        faviconUrl: m['favicon_url'] as String?,
        isRead: (m['is_read'] as int? ?? 0) == 1,
        savedAt: m['saved_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
        deletedAt: m['deleted_at'] as int?,
      );
}

class HistoryEntry {
  const HistoryEntry({
    required this.id,
    required this.url,
    required this.title,
    this.faviconUrl,
    this.visitCount = 1,
    required this.lastVisitedAt,
  });

  final String id;
  final String url;
  final String title;
  final String? faviconUrl;
  final int visitCount;
  final int lastVisitedAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'url': url,
        'title': title,
        'favicon_url': faviconUrl,
        'visit_count': visitCount,
        'last_visited_at': lastVisitedAt,
      };

  factory HistoryEntry.fromMap(Map<String, Object?> m) => HistoryEntry(
        id: m['id'] as String,
        url: m['url'] as String,
        title: m['title'] as String? ?? '',
        faviconUrl: m['favicon_url'] as String?,
        visitCount: m['visit_count'] as int? ?? 1,
        lastVisitedAt: m['last_visited_at'] as int? ?? 0,
      );
}

class SiteSettings {
  const SiteSettings({
    required this.domain,
    this.adblockEnabled = true,
    this.zoomScale = 1.0,
    this.desktopModeDefault = false,
    required this.updatedAt,
  });

  final String domain;
  final bool adblockEnabled;
  final double zoomScale;
  final bool desktopModeDefault;
  final int updatedAt;

  SiteSettings copyWith({
    bool? adblockEnabled,
    double? zoomScale,
    bool? desktopModeDefault,
    int? updatedAt,
  }) {
    return SiteSettings(
      domain: domain,
      adblockEnabled: adblockEnabled ?? this.adblockEnabled,
      zoomScale: zoomScale ?? this.zoomScale,
      desktopModeDefault: desktopModeDefault ?? this.desktopModeDefault,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'domain': domain,
        'adblock_enabled': adblockEnabled ? 1 : 0,
        'zoom_scale': zoomScale,
        'desktop_mode_default': desktopModeDefault ? 1 : 0,
        'updated_at': updatedAt,
      };

  factory SiteSettings.fromMap(Map<String, Object?> m) => SiteSettings(
        domain: m['domain'] as String,
        adblockEnabled: (m['adblock_enabled'] as int? ?? 1) == 1,
        zoomScale: (m['zoom_scale'] as num? ?? 1.0).toDouble(),
        desktopModeDefault: (m['desktop_mode_default'] as int? ?? 0) == 1,
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

class SearchEngineConfig {
  const SearchEngineConfig({
    required this.id,
    required this.name,
    required this.bang,
    required this.queryTemplate,
    this.suggestTemplate,
    this.isDefault = false,
    this.isBuiltIn = false,
    required this.updatedAt,
  });

  final String id;
  final String name;
  final String bang; // e.g. "g", "yt", "w" (without leading !)
  final String queryTemplate; // e.g. "https://www.google.com/search?q={query}"
  final String? suggestTemplate;
  final bool isDefault;
  final bool isBuiltIn;
  final int updatedAt;

  String buildSearchUrl(String query) {
    final encoded = Uri.encodeQueryComponent(query);
    return queryTemplate.replaceAll('{query}', encoded);
  }

  SearchEngineConfig copyWith({
    String? name,
    String? bang,
    String? queryTemplate,
    String? suggestTemplate,
    bool? isDefault,
    int? updatedAt,
  }) {
    return SearchEngineConfig(
      id: id,
      name: name ?? this.name,
      bang: bang ?? this.bang,
      queryTemplate: queryTemplate ?? this.queryTemplate,
      suggestTemplate: suggestTemplate ?? this.suggestTemplate,
      isDefault: isDefault ?? this.isDefault,
      isBuiltIn: isBuiltIn,
      updatedAt: updatedAt ?? this.updatedAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'name': name,
        'bang': bang,
        'query_template': queryTemplate,
        'suggest_template': suggestTemplate,
        'is_default': isDefault ? 1 : 0,
        'is_built_in': isBuiltIn ? 1 : 0,
        'updated_at': updatedAt,
      };

  factory SearchEngineConfig.fromMap(Map<String, Object?> m) =>
      SearchEngineConfig(
        id: m['id'] as String,
        name: m['name'] as String,
        bang: m['bang'] as String,
        queryTemplate: m['query_template'] as String,
        suggestTemplate: m['suggest_template'] as String?,
        isDefault: (m['is_default'] as int? ?? 0) == 1,
        isBuiltIn: (m['is_built_in'] as int? ?? 0) == 1,
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

enum DownloadStatus { queued, downloading, completed, failed, canceled }

class DownloadItem {
  const DownloadItem({
    required this.id,
    required this.url,
    required this.fileName,
    required this.filePath,
    this.mimeType = 'application/octet-stream',
    this.totalBytes = -1,
    this.receivedBytes = 0,
    this.status = DownloadStatus.queued,
    this.errorMessage,
    required this.createdAt,
  });

  final String id;
  final String url;
  final String fileName;
  final String filePath;
  final String mimeType;
  final int totalBytes;
  final int receivedBytes;
  final DownloadStatus status;
  final String? errorMessage;
  final int createdAt;

  double? get progress =>
      totalBytes > 0 ? (receivedBytes / totalBytes).clamp(0.0, 1.0) : null;

  DownloadItem copyWith({
    String? fileName,
    String? filePath,
    String? mimeType,
    int? totalBytes,
    int? receivedBytes,
    DownloadStatus? status,
    String? errorMessage,
  }) {
    return DownloadItem(
      id: id,
      url: url,
      fileName: fileName ?? this.fileName,
      filePath: filePath ?? this.filePath,
      mimeType: mimeType ?? this.mimeType,
      totalBytes: totalBytes ?? this.totalBytes,
      receivedBytes: receivedBytes ?? this.receivedBytes,
      status: status ?? this.status,
      errorMessage: errorMessage ?? this.errorMessage,
      createdAt: createdAt,
    );
  }

  Map<String, Object?> toMap() => {
        'id': id,
        'url': url,
        'file_name': fileName,
        'file_path': filePath,
        'mime_type': mimeType,
        'total_bytes': totalBytes,
        'received_bytes': receivedBytes,
        'status': status.name,
        'error_message': errorMessage,
        'created_at': createdAt,
      };

  factory DownloadItem.fromMap(Map<String, Object?> m) => DownloadItem(
        id: m['id'] as String,
        url: m['url'] as String,
        fileName: m['file_name'] as String,
        filePath: m['file_path'] as String,
        mimeType: m['mime_type'] as String? ?? 'application/octet-stream',
        totalBytes: m['total_bytes'] as int? ?? -1,
        receivedBytes: m['received_bytes'] as int? ?? 0,
        status: DownloadStatus.values.firstWhere(
          (e) => e.name == (m['status'] as String? ?? 'queued'),
          orElse: () => DownloadStatus.queued,
        ),
        errorMessage: m['error_message'] as String?,
        createdAt: m['created_at'] as int? ?? 0,
      );
}

class AppSettings {
  const AppSettings({
    this.themeMode = ThemeMode.system,
    this.privateBiometricLock = false,
    this.adblockGlobalEnabled = true,
    this.defaultAutoArchiveHours = 0,
    this.liveSuggestionsEnabled = true,
  });

  final ThemeMode themeMode;
  final bool privateBiometricLock;
  final bool adblockGlobalEnabled;
  final int defaultAutoArchiveHours;
  final bool liveSuggestionsEnabled;

  AppSettings copyWith({
    ThemeMode? themeMode,
    bool? privateBiometricLock,
    bool? adblockGlobalEnabled,
    int? defaultAutoArchiveHours,
    bool? liveSuggestionsEnabled,
  }) {
    return AppSettings(
      themeMode: themeMode ?? this.themeMode,
      privateBiometricLock: privateBiometricLock ?? this.privateBiometricLock,
      adblockGlobalEnabled: adblockGlobalEnabled ?? this.adblockGlobalEnabled,
      defaultAutoArchiveHours:
          defaultAutoArchiveHours ?? this.defaultAutoArchiveHours,
      liveSuggestionsEnabled:
          liveSuggestionsEnabled ?? this.liveSuggestionsEnabled,
    );
  }
}

/// Encrypted credential row stored in SQLite (`saved_logins`).
/// The password itself is encrypted with AES-256-GCM using a hardware-backed
/// master key in OS Keystore / Keychain.
class SavedLoginRecord {
  const SavedLoginRecord({
    required this.id,
    required this.originUrl,
    required this.domain,
    required this.title,
    required this.username,
    required this.encryptedPassword,
    required this.nonce,
    required this.mac,
    this.notes = '',
    required this.createdAt,
    required this.updatedAt,
  });

  final String id;
  final String originUrl;
  final String domain;
  final String title;
  final String username;
  final String encryptedPassword;
  final String nonce;
  final String mac;
  final String notes;
  final int createdAt;
  final int updatedAt;

  Map<String, Object?> toMap() => {
        'id': id,
        'origin_url': originUrl,
        'domain': domain,
        'title': title,
        'username': username,
        'encrypted_password': encryptedPassword,
        'nonce': nonce,
        'mac': mac,
        'notes': notes,
        'created_at': createdAt,
        'updated_at': updatedAt,
      };

  factory SavedLoginRecord.fromMap(Map<String, Object?> m) => SavedLoginRecord(
        id: m['id'] as String,
        originUrl: m['origin_url'] as String? ?? '',
        domain: m['domain'] as String? ?? '',
        title: m['title'] as String? ?? '',
        username: m['username'] as String? ?? '',
        encryptedPassword: m['encrypted_password'] as String? ?? '',
        nonce: m['nonce'] as String? ?? '',
        mac: m['mac'] as String? ?? '',
        notes: m['notes'] as String? ?? '',
        createdAt: m['created_at'] as int? ?? 0,
        updatedAt: m['updated_at'] as int? ?? 0,
      );
}

/// Ephemeral in-memory representation used ONLY during import, user reveal, or
/// encrypted Wi-Fi transfer.
class DecryptedLogin {
  const DecryptedLogin({
    required this.originUrl,
    required this.domain,
    required this.title,
    required this.username,
    required this.password,
    this.notes = '',
  });

  final String originUrl;
  final String domain;
  final String title;
  final String username;
  final String password;
  final String notes;

  Map<String, dynamic> toJson() => {
        'origin_url': originUrl,
        'domain': domain,
        'title': title,
        'username': username,
        'password': password,
        'notes': notes,
      };

  factory DecryptedLogin.fromJson(Map<String, dynamic> m) => DecryptedLogin(
        originUrl: m['origin_url'] as String? ?? '',
        domain: m['domain'] as String? ?? '',
        title: m['title'] as String? ?? '',
        username: m['username'] as String? ?? '',
        password: m['password'] as String? ?? '',
        notes: m['notes'] as String? ?? '',
      );
}
