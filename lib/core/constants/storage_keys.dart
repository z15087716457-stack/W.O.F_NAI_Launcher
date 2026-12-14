/// 存储键名常量
class StorageKeys {
  StorageKeys._();

  static const String floatingResourceWindows = 'floating_resource_windows_v1';

  // Secure Storage Keys (敏感数据)
  static const String accessToken = 'nai_access_token';
  static const String tokenExpiry = 'nai_token_expiry';
  static const String userEmail = 'nai_user_email';

  // Token 存储（按账号ID）
  static const String accountTokenPrefix = 'nai_account_token_';

  // Access Key 存储（用于 JWT token 刷新，按账号ID）
  static const String accountAccessKeyPrefix = 'nai_account_access_key_';

  // Hive Box Names
  static const String settingsBox = 'settings';
  static const String historyBox = 'history';
  static const String cacheBox = 'cache';
  static const String tagCacheBox = 'tag_cache';
  static const String galleryBox = 'gallery';
  static const String localMetadataCacheBox = 'local_metadata_cache';
  static const String warmupMetricsBox = 'warmup_metrics';
  static const String tagFavoritesBox = 'tag_favorites';
  static const String tagTemplatesBox = 'tag_templates';
  static const String localFavoritesBox = 'local_favorites';
  static const String searchIndexBox = 'search_index';
  static const String favoritesBox = 'favorites';
  static const String tagsBox = 'tags';
  static const String collectionsBox = 'collections';
  static const String promptBlockLibraryBox = 'prompt_block_library_v1';
  static const String promptWorkspaceStateBox = 'prompt_workspace_state_v1';
  static const String styleExploreRunsBox = 'style_explore_runs_v1';

  // Settings Keys
  static const String themeType = 'theme_type';
  static const String studioThemeMode = 'studio_theme_mode';
  static const String fontFamily = 'font_family';
  static const String fontScale = 'font_scale';
  static const String uiScale = 'ui_scale';
  static const String workspaceFontScale = 'workspace_font_scale';
  static const String promptAutocompleteEnabled = 'prompt_autocomplete_enabled';
  static const String settingsFontScale = 'settings_font_scale';
  static const String locale = 'locale';
  static const String fileLoggingEnabled = 'file_logging_enabled';

  // Window State Keys (窗口状态)
  static const String windowWidth = 'window_width';
  static const String windowHeight = 'window_height';
  static const String windowX = 'window_x';
  static const String windowY = 'window_y';

  // UI Layout State Keys (UI布局状态)
  static const String rightPanelExpanded = 'right_panel_expanded';
  static const String promptMaximized = 'prompt_maximized';
  static const String historyClickBehavior = 'history_click_behavior';
  static const String simpleOutputViewer = 'simple_output_viewer';
  static const String simpleViewerGroupBatches = 'simple_viewer_group_batches';
  static const String thumbnailCacheLimitGb = 'thumbnail_cache_limit_gb';
  static const String nestedThumbsCleanedRoot = 'nested_thumbs_cleaned_root';
  static const String canvasLockCamera = 'canvas_lock_camera';
  static const String canvasReducedMotion = 'canvas_reduced_motion';
  static const String canvasZoomToFill = 'canvas_zoom_to_fill';
  static const String canvasImageBackground = 'canvas_image_background';
  static const String canvasChannelPreferences = 'canvas_channel_preferences';
  static const String canvasPinnedImages = 'canvas_pinned_images';
  static const String mainNavRailExpanded = 'main_nav_rail_expanded';
  static const String mainNavHiddenBranches = 'main_nav_hidden_branches';
  static const String mainNavCtrlNumbers = 'main_nav_ctrl_numbers';
  static const String mainNavCtrlHintSeen = 'main_nav_ctrl_hint_seen';
  static const String mainNavRailCollapseMigrated =
      'main_nav_rail_collapse_migrated';
  static const String webLeftPanelWidth = 'web_left_panel_width';
  static const String webLeftPanelExpanded = 'web_left_panel_expanded';
  static const String blockLibraryPanelExpanded =
      'block_library_panel_expanded';
  static const String blockLibraryPanelWidth = 'block_library_panel_width';
  static const String blockPaletteToolPinned = 'block_palette_tool_pinned';
  static const String translationToolPinned = 'translation_tool_pinned';
  static const String naiAgentToolPinned = 'nai_agent_tool_pinned';
  static const String naiAgentOpenOnStartup = 'nai_agent_open_on_startup';
  static const String blockLibraryPanelToolPinned =
      'block_library_panel_tool_pinned';
  static const String blockLibraryPanelBlocksSplit =
      'block_library_panel_blocks_split';
  static const String styleExploreGridLarge = 'style_explore_grid_large';
  static const String styleExploreEditorWidth = 'style_explore_editor_width';
  static const String styleExploreInspectorWidth =
      'style_explore_inspector_width';
  static const String styleExploreInspectorVisible =
      'style_explore_inspector_visible';

  // Panel Expansion State Keys (面板展开状态)
  static const String advancedOptionsExpanded = 'advanced_options_expanded';
  static const String img2imgExpanded = 'img2img_expanded';
  static const String vibeTransferExpanded = 'vibe_transfer_expanded';
  static const String preciseRefExpanded = 'precise_ref_expanded';

  // Panel Width Keys (面板宽度)
  static const String historyPanelWidth = 'history_panel_width';
  static const String defaultModel = 'default_model';
  static const String defaultModelMode = 'default_model_mode';
  static const String defaultSampler = 'default_sampler';
  static const String defaultSteps = 'default_steps';
  static const String defaultScale = 'default_scale';
  static const String defaultWidth = 'default_width';
  static const String defaultHeight = 'default_height';
  static const String selectedResolutionPresetId =
      'selected_resolution_preset_id';
  static const String imageSavePath = 'image_save_path';
  static const String autoSaveImages = 'auto_save_images';

  // Legacy extra roots are read only when upgrading to independent sources.
  static const String galleryExtraRoots = 'gallery_extra_roots_v1';
  static const String gallerySourcePaths = 'gallery_source_paths_v2';
  static const String galleryCategoryBasePath = 'gallery_category_base_path_v2';

  static const String shareStripMetadata = 'share_strip_metadata';
  static const String addQualityTags = 'add_quality_tags';
  static const String ucPresetType = 'uc_preset_type';

  // 质量词预设（新版）
  static const String qualityPresetMode = 'quality_preset_mode';
  static const String qualityPresetCustomId = 'quality_preset_custom_id';
  static const String qualityPresetCustomIds =
      'quality_preset_custom_ids'; // 自定义条目ID列表

  // 负面词自定义条目
  static const String ucPresetCustomId = 'uc_preset_custom_id';
  static const String ucPresetCustomIds = 'uc_preset_custom_ids'; // 自定义条目ID列表
  static const String imagesPerRequest = 'images_per_request';
  static const String enableAutocomplete = 'enable_autocomplete';
  static const String autocompleteResultLimit = 'autocomplete_result_limit';
  static const String tagExpansionResultLimit = 'tag_expansion_result_limit';
  static const String autocompleteShowAliases = 'autocomplete_show_aliases';
  static const String autocompleteShowTranslations =
      'autocomplete_show_translations';
  static const String autocompleteAutoComma = 'autocomplete_auto_comma';
  static const String autocompleteDanbooruEnabled =
      'autocomplete_danbooru_enabled';
  static const String autocompleteLlmTranslationEnabled =
      'autocomplete_llm_translation_enabled';
  static const String autocompleteMigrationVersion =
      'autocomplete_migration_version';
  static const String autoFormatPrompt = 'auto_format_prompt';
  static const String highlightEmphasis = 'highlight_emphasis';
  static const String sdSyntaxAutoConvert = 'sd_syntax_auto_convert';
  static const String enablePromptWeightScroll = 'enable_prompt_weight_scroll';
  static const String promptWeightScrollModifier =
      'prompt_weight_scroll_modifier';

  // Last Generation Params Keys (持久化上次使用的参数)
  static const String lastPrompt = 'last_prompt';
  static const String lastNegativePrompt = 'last_negative_prompt';
  static const String lastSmea = 'last_smea';
  static const String lastSmeaDyn = 'last_smea_dyn';
  static const String lastCfgRescale = 'last_cfg_rescale';
  static const String lastNoiseSchedule = 'last_noise_schedule';
  static const String lastVarietyPlus = 'last_variety_plus';
  static const String lastTransparentBackground = 'last_transparent_background';
  static const String generationImg2ImgEnabled = 'generation_img2img_enabled';

  // Gallery Keys (画廊相关)
  static const String generationHistory = 'generation_history';
  static const String historyIndex = 'history_index';
  static const String favoriteImages = 'favorite_images';

  // Tag Cache Keys (标签缓存相关)
  static const String tagCacheData = 'tag_cache_data';

  // Tag Favorites Keys (标签收藏相关)
  static const String tagFavoritesData = 'tag_favorites_data';

  // Tag Templates Keys (标签模板相关)
  static const String tagTemplatesData = 'tag_templates_data';

  // Local Gallery Keys (本地画廊相关)
  static const String hasSeenLocalGalleryTip = 'has_seen_local_gallery_tip';

  /// 本地画廊视图模式：true=瀑布流（默认），false=网格
  /// （旧布尔键，V2 起只读迁移，保留不删供旧版本降级读取）
  static const String localGalleryViewMode = 'local_gallery_view_mode';

  /// 本地画廊视图模式 V2（GalleryViewMode.name，默认 masonry）
  static const String localGalleryViewModeV2 = 'local_gallery_view_mode_v2';

  /// 本地画廊分类树已展开的分类/收藏集文件夹 id 列表（持久化，重启保留）
  static const String galleryCategoryTreeExpandedIds =
      'gallery_category_tree_expanded_ids';

  /// 本地画廊侧栏已收起的分组（collections / folders / dateFolders）
  static const String gallerySidebarCollapsedSections =
      'gallery_sidebar_collapsed_sections';

  /// 本地画廊按时间分组方式（GalleryGroupMode.name，默认 day）
  static const String localGalleryGroupMode = 'local_gallery_group_mode';

  /// 本地画廊右侧详情面板是否展开（默认 true）
  static const String localGalleryInspectorVisible =
      'local_gallery_inspector_visible';

  /// 本地画廊逻辑列宽（px，140~480，默认 260）
  static const String localGalleryColumnWidth = 'local_gallery_column_width';

  /// 本地画廊缩略图质量（GalleryThumbnailQuality.name，默认 hd）
  static const String localGalleryThumbnailQuality =
      'local_gallery_thumbnail_quality';

  /// 提示词块管理页视图模式：list 或 grid。
  static const String promptBlockLibraryViewMode =
      'prompt_block_library_view_mode';

  /// 提示词块管理页网格卡片宽度（约 100~320，步进 20，默认 220）。
  static const String promptBlockLibraryCardWidth =
      'prompt_block_library_card_width';

  /// 旧版详细/紧凑列表视图键，保留供旧数据读取兼容。
  static const String promptBlockLibraryCompactView =
      'prompt_block_library_compact_view';

  /// 提示词块管理页内容排序字段（custom/updated/title/color/icon）。
  static const String promptBlockLibrarySortField =
      'prompt_block_library_sort_field';

  /// 提示词块管理页内容排序是否倒序。
  static const String promptBlockLibrarySortDescending =
      'prompt_block_library_sort_descending';

  /// 块库侧栏收藏区与文件夹区的高度分割比例（0.2~0.8，默认 0.4）
  static const String promptBlockSidebarFavoritesSplit =
      'prompt_block_sidebar_favorites_split';

  /// 块选择器对话框最近选择的文件夹 ID。
  static const String promptBlockPickerFolderId =
      'prompt_block_picker_folder_id';

  /// 在线画廊逻辑列宽（px，140~480，默认 200）
  static const String onlineGalleryColumnWidth = 'online_gallery_column_width';

  /// 本地画廊 NAI-only 过滤（默认 true：只看 NAI 生成的图）
  static const String localGalleryNaiOnly = 'local_gallery_nai_only';

  /// 本地画廊排序字段（GallerySortField.name 字符串）
  static const String localGallerySortField = 'local_gallery_sort_field';

  static const String localGallerySearchHistory =
      'local_gallery_search_history';

  /// 本地画廊排序方向（GallerySortDirection.name 字符串）
  static const String localGallerySortDirection =
      'local_gallery_sort_direction';

  /// 本地画廊删除池（软删文件路径列表，JSON string；下次启动时物理清理）
  static const String galleryDeletePool = 'gallery_delete_pool_v1';

  // Vibe Library Keys (Vibe库相关)
  static const String vibeLibrarySavePath = 'vibe_library_save_path';
  static const String preciseRefLibrarySavePath =
      'precise_ref_library_save_path';
  static const String vibeRecentCollapsed = 'vibe_recent_collapsed';

  // Proxy Settings (代理设置)
  static const String proxyEnabled = 'proxy_enabled';
  static const String proxyMode = 'proxy_mode';
  static const String proxyManualHost = 'proxy_manual_host';
  static const String proxyManualPort = 'proxy_manual_port';

  // Fixed Tags 已随 FEAT-5 退役；旧设置键字面量保留在
  // FixedTagMigrationService._legacySettingKeys 中供一次性迁移清理。

  // Tag Library 已随 B7b 退役；旧设置键字面量保留在
  // TagLibraryMigrationService 中供一次性迁移读取。

  // Statistics Cache (统计数据缓存)
  static const String statisticsCacheBox = 'statistics_cache';
  static const String statisticsCacheData = 'statistics_cache_data';
  static const String statisticsCacheMetadata = 'statistics_cache_metadata';

  // Notification Settings (音效设置)
  static const String notificationSoundEnabled = 'notification_sound_enabled';
  static const String notificationCustomSoundPath =
      'notification_custom_sound_path';

  // Update Check Keys (更新检查相关)
  static const String lastUpdateCheckTime = 'last_update_check_time';
  static const String lastUpdateCheckAttemptTime =
      'last_update_check_attempt_time';
  static const String skippedUpdateVersion = 'skipped_update_version';
  static const String lastKnownUpdateVersion = 'last_known_update_version';
  static const String updateRemindAfter = 'update_remind_after';
  static const String includePrereleaseUpdates = 'include_prerelease_updates';

  // Data Source Cache Settings (数据源缓存设置)
  static const String hfTranslationRefreshInterval =
      'hf_translation_refresh_interval';
  static const String hfTranslationLastUpdate = 'hf_translation_last_update';
  static const String danbooruTagsHotThreshold = 'danbooru_tags_hot_threshold';
  static const String danbooruTagsHotPreset = 'danbooru_tags_hot_preset';
  static const String danbooruTagsLastUpdate = 'danbooru_tags_last_update';
  static const String danbooruTagsRefreshInterval =
      'danbooru_tags_refresh_interval';
  static const String danbooruTagsRefreshIntervalDays =
      'danbooru_tags_refresh_interval_days';
  static const String tipJournal = 'tip_journal_v1';

  static const String firstLaunchVersion = 'first_launch_version';
  static const String enableSmartTagRecommendation =
      'enable_smart_tag_recommendation';
  static const String enableCooccurrenceRecommendation =
      'enable_cooccurrence_recommendation';

  // Prompt Assistant
  static const String promptAssistantConfigJson =
      'prompt_assistant_config_json';
  static const String providerConnectionHealthV1 =
      'provider_connection_health_v1';
  static const String providerModelListCacheV1 = 'provider_model_list_cache_v1';
  static const String promptAssistantApiKeyPrefix = 'prompt_assistant_api_key_';
  static const String promptAssistantHeadersPrefix =
      'prompt_assistant_headers_v1_';

  // 在线画廊凭据（系统安全存储）
  static const String onlineGalleryDanbooruCredentialsV1 =
      'online_gallery_danbooru_credentials_v1';
  static const String onlineGalleryGelbooruCredentialsV1 =
      'online_gallery_gelbooru_credentials_v1';

  // Danbooru 画师同步设置
  // 分类阈值配置（V2新增）
  static const String danbooruCategoryThresholds =
      'danbooru_category_thresholds';

  // 五个类别的独立热度阈值
  static const String danbooruGeneralThreshold = 'danbooru_general_threshold';
  static const String danbooruArtistThreshold = 'danbooru_artist_threshold';
  static const String danbooruCharacterThreshold =
      'danbooru_character_threshold';
  static const String danbooruCopyrightThreshold =
      'danbooru_copyright_threshold';
  static const String danbooruMetaThreshold = 'danbooru_meta_threshold';

  // 共现数据刷新间隔
  static const String cooccurrenceRefreshInterval =
      'cooccurrence_refresh_interval';

  // 数据源后台刷新相关
  static const String pendingDataSourceRefresh = 'pending_data_source_refresh';

  static const String onlineGalleryRecentPrefix = 'online_gallery_recent_';
  static const String onlineGallerySidebarOpen = 'online_gallery_sidebar_open';
  static const String onlineGalleryInspectorOpen =
      'online_gallery_inspector_open';
  static const String onlineGallerySendMode = 'online_gallery_send_mode';
  static const String onlineGalleryLastSource = 'online_gallery_last_source';
  static const String onlineGallerySourceOrder = 'online_gallery_source_order';
  static const String onlineGalleryCodexState = 'online_gallery_codex_state_v1';
  static const String onlineGalleryCodexRelay = 'online_gallery_codex_relay_v1';
  static const String onlineGalleryCodexFavorites =
      'online_gallery_codex_favorites_v1';
  static const String onlineGalleryCodexRecent =
      'online_gallery_codex_recent_v1';

  // 在线画廊黑名单设置
  static const String onlineGalleryBlacklistTags =
      'online_gallery_blacklist_tags';
  static const String onlineGalleryRemoteBlacklistTags =
      'online_gallery_remote_blacklist_tags';
  static const String onlineGalleryBlacklistAutoSync =
      'online_gallery_blacklist_auto_sync';
  static const String onlineGalleryBlacklistLastSyncAt =
      'online_gallery_blacklist_last_sync_at';
  static const String onlineGalleryBlacklistLastSyncError =
      'online_gallery_blacklist_last_sync_error';

  // ComfyUI 设置
  static const String comfyuiEnabled = 'comfyui_enabled';
  static const String comfyuiServerUrl = 'comfyui_server_url';
  static const String comfyuiUpscaleModel = 'comfyui_upscale_model';
  static const String comfyuiUpscaleRegularModel =
      'comfyui_upscale_regular_model';
  static const String comfyuiUpscaleSeedvr2Model =
      'comfyui_upscale_seedvr2_model';
  static const String comfyuiUpscaleScale = 'comfyui_upscale_scale';
  static const String comfyuiUpscaleBackend = 'comfyui_upscale_backend';
  static const String localUpscaleBackend = 'local_upscale_backend';
  static const String localUpscaleModel = 'local_upscale_model';
  static const String localUpscaleScale = 'local_upscale_scale';
  static const String localSeedvr2Model = 'local_seedvr2_model';
  static const String localSeedvr2Options = 'local_seedvr2_options';
  static const String comfyuiUpscaleModule = 'comfyui_upscale_module';
  static const String comfyuiSeedvr2VaeTileSize =
      'comfyui_seedvr2_vae_tile_size';
  static const String comfyuiSeedvr2Tiled = 'comfyui_seedvr2_tiled';
  static const String comfyuiSeedvr2TileSize = 'comfyui_seedvr2_tile_size';
  static const String comfyuiSeedvr2BlocksToSwap =
      'comfyui_seedvr2_blocks_to_swap';

  // Krita Bridge 设置
  static const String agentBridgeEnabled = 'agent_bridge_enabled';
  static const String kritaBridgeEnabled = 'krita_bridge_enabled';

  // 工作流设置
  static const String workflowEnhanceMagnitude = 'workflow_enhance_magnitude';
  static const String workflowEnhanceLocal = 'workflow_enhance_local';
  static const String workflowEnhanceShowIndividualSettings =
      'workflow_enhance_show_individual_settings';
  static const String workflowEnhanceUpscaleFactor =
      'workflow_enhance_upscale_factor';
  static const String workflowEnhanceStrength = 'workflow_enhance_strength';
  static const String workflowEnhanceNoise = 'workflow_enhance_noise';
  static const String workflowEnhanceMaxUpscale =
      'workflow_enhance_max_upscale';

  // 保护模式设置
  static const String protectionMode = 'protection_mode';
  static const String protectionConfirmDangerousActions =
      'protection_confirm_dangerous_actions';
  static const String protectionWarnExternalImageSend =
      'protection_warn_external_image_send';
  static const String protectionPreventOverwrite =
      'protection_prevent_overwrite';
  static const String protectionWarnHighAnlasCost =
      'protection_warn_high_anlas_cost';
  static const String protectionHighAnlasCostThreshold =
      'protection_high_anlas_cost_threshold';
  static const String protectionConfirmOpusExhausted =
      'protection_confirm_opus_exhausted';
  static const String protectionWarnLowOpusBattery =
      'protection_warn_low_opus_battery';
  static const String protectionLowOpusBatteryThreshold =
      'protection_low_opus_battery_threshold';
  static const String opusBatteryCapsuleStyle = 'opus_battery_capsule_style';
  static const String protectionLimitGenerationInterval =
      'protection_limit_generation_interval';
  static const String protectionGenerationIntervalSeconds =
      'protection_generation_interval_seconds';
  static const String protectionGenerationIntervalJitterPercent =
      'protection_generation_interval_jitter_percent';

  // 旧版资产保护 key，保留读取兼容。
  static const String assetProtectionMode = 'asset_protection_mode';
}
