import 'dart:async';
import 'dart:io' show Platform;

import 'package:PiliPlus/plugin/pl_player/controller.dart';
import 'package:PiliPlus/utils/extension/get_ext.dart';
import 'package:PiliPlus/utils/storage.dart';
import 'package:PiliPlus/utils/utils.dart';
import 'package:flutter/widgets.dart';
import 'package:get/get.dart';

enum LinuxVimZone {
  scroll('滚屏'),
  cards('选卡'),
  sidebar('侧栏'),
  player('播放');

  final String label;
  const LinuxVimZone(this.label);
}

sealed class SplitMediaEntry {
  final String heroTag;
  const SplitMediaEntry({required this.heroTag});
}

final class SplitVideoEntry extends SplitMediaEntry {
  final Map arguments;
  const SplitVideoEntry({
    required this.arguments,
    required super.heroTag,
  });
}

final class SplitLiveEntry extends SplitMediaEntry {
  final int roomId;
  const SplitLiveEntry({
    required this.roomId,
    required super.heroTag,
  });
}

/// Manages Linux desktop split-screen playback (right pane video/live while
/// keeping home feed and search interactive on the left pane) and coordinates
/// Vim keyboard focus zones across panes.
class LinuxSplitController extends GetxController {
  static const String _splitEnabledKey = 'linuxSplitEnabled';
  static const String _splitRatioKey = 'linuxSplitRatio';

  static LinuxSplitController? get maybeInstance =>
      Platform.isLinux ? Get.safeFind<LinuxSplitController>() : null;

  /// Active embedded video arguments so deep descendants inside VideoDetailPageV
  /// that read arguments during initState can resolve them safely.
  static Map? currentEmbeddedVideoArgs;

  final RxBool splitEnabled = false.obs;
  final RxDouble splitRatio = 0.52.obs;
  final Rxn<SplitMediaEntry> activeMedia = Rxn<SplitMediaEntry>();
  final RxBool playerFullScreen = false.obs;

  /// Active Vim focus zone inside LinuxShell.
  final Rx<LinuxVimZone> vimZone = LinuxVimZone.scroll.obs;

  /// Embedded search keyword shown in the left pane (null = normal shell tabs).
  final RxnString activeSearchKeyword = RxnString();
  int searchNonce = 0;

  int _swapToken = 0;
  Worker? _fsWorker;
  PlPlayerController? _boundPlayer;

  bool get hasActiveMedia => activeMedia.value != null;
  bool get isSplitVisible => splitEnabled.value && activeMedia.value != null;

  @override
  void onInit() {
    super.onInit();
    splitEnabled.value = GStorage.setting.get(
      _splitEnabledKey,
      defaultValue: false,
    );
    final savedRatio = GStorage.setting.get(_splitRatioKey);
    if (savedRatio is num) {
      splitRatio.value = savedRatio.toDouble().clamp(0.32, 0.68);
    }
  }

  void setSplitEnabled(bool enabled) {
    if (splitEnabled.value == enabled) return;
    splitEnabled.value = enabled;
    GStorage.setting.put(_splitEnabledKey, enabled);
    if (!enabled && activeMedia.value != null) {
      closeMedia();
    }
  }

  void toggleSplitEnabled() => setSplitEnabled(!splitEnabled.value);

  void updateSplitRatio(double ratio, {bool persist = false}) {
    final clamped = ratio.clamp(0.32, 0.68);
    splitRatio.value = clamped;
    if (persist) {
      GStorage.setting.put(_splitRatioKey, clamped);
    }
  }

  void setVimZone(LinuxVimZone zone) {
    if (zone == LinuxVimZone.player && !isSplitVisible) {
      vimZone.value = LinuxVimZone.scroll;
      return;
    }
    vimZone.value = zone;
  }

  void openSearchInLeftPane(String keyword) {
    final trimmed = keyword.trim();
    if (trimmed.isEmpty) return;
    searchNonce++;
    activeSearchKeyword.value = trimmed;
    vimZone.value = LinuxVimZone.scroll;
  }

  void closeSearchInLeftPane() {
    if (activeSearchKeyword.value != null) {
      activeSearchKeyword.value = null;
      vimZone.value = LinuxVimZone.scroll;
    }
  }

  void bindPlayerFullscreen(PlPlayerController? player) {
    if (identical(_boundPlayer, player)) return;
    _fsWorker?.dispose();
    _fsWorker = null;
    _boundPlayer = player;
    if (player == null) {
      playerFullScreen.value = false;
      return;
    }
    playerFullScreen.value = player.isFullScreen.value;
    _fsWorker = ever<bool>(player.isFullScreen, (fs) {
      playerFullScreen.value = fs;
    });
  }

  /// Open a video in the right split pane. If media is already mounted, clears
  /// it first and waits one frame so PlPlayerController ref-count & native
  /// player teardown complete cleanly before mounting the new video.
  Future<void> openVideo(Map rawArguments) async {
    final token = ++_swapToken;
    if (!splitEnabled.value) {
      splitEnabled.value = true;
      GStorage.setting.put(_splitEnabledKey, true);
    }
    final heroTag =
        'split_v_${DateTime.now().microsecondsSinceEpoch}_${Utils.generateRandomString(4)}';
    final args = Map<dynamic, dynamic>.from(rawArguments)
      ..['heroTag'] = heroTag;

    if (activeMedia.value != null) {
      bindPlayerFullscreen(null);
      currentEmbeddedVideoArgs = null;
      activeMedia.value = null;
      await WidgetsBinding.instance.endOfFrame;
      if (token != _swapToken || isClosed) return;
    }

    currentEmbeddedVideoArgs = args;
    activeMedia.value = SplitVideoEntry(arguments: args, heroTag: heroTag);
  }

  /// Open a live room in the right split pane with clean teardown of any
  /// existing embedded player.
  Future<void> openLive(int roomId) async {
    final token = ++_swapToken;
    if (!splitEnabled.value) {
      splitEnabled.value = true;
      GStorage.setting.put(_splitEnabledKey, true);
    }
    final heroTag =
        'split_l_${DateTime.now().microsecondsSinceEpoch}_${Utils.generateRandomString(4)}';

    if (activeMedia.value != null) {
      bindPlayerFullscreen(null);
      currentEmbeddedVideoArgs = null;
      activeMedia.value = null;
      await WidgetsBinding.instance.endOfFrame;
      if (token != _swapToken || isClosed) return;
    }

    activeMedia.value = SplitLiveEntry(roomId: roomId, heroTag: heroTag);
  }

  void closeMedia() {
    _swapToken++;
    final player = _boundPlayer ?? PlPlayerController.instance;
    if (player != null && player.isFullScreen.value) {
      player.triggerFullScreen(status: false);
    }
    bindPlayerFullscreen(null);
    currentEmbeddedVideoArgs = null;
    activeMedia.value = null;
    if (vimZone.value == LinuxVimZone.player) {
      vimZone.value = LinuxVimZone.scroll;
    }
  }

  /// Expand the currently embedded split media into a full-page route.
  Future<void> expandToFullPage() async {
    final entry = activeMedia.value;
    if (entry == null) return;
    closeMedia();
    setSplitEnabled(false);
    await WidgetsBinding.instance.endOfFrame;
    switch (entry) {
      case SplitVideoEntry(:final arguments):
        final freshArgs = Map<dynamic, dynamic>.from(arguments)
          ..['heroTag'] = Utils.makeHeroTag(arguments['cid']);
        Get.toNamed('/videoV', arguments: freshArgs);
      case SplitLiveEntry(:final roomId):
        Get.toNamed('/liveRoom', arguments: roomId);
    }
  }

  /// Dock a full-page video into the right split pane and return to the shell.
  void dockVideoFromFullPage(Map rawArguments) {
    final args = Map<dynamic, dynamic>.from(rawArguments);
    Get.until((route) => route.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(openVideo(args));
    });
  }

  /// Dock a full-page live room into the right split pane and return to shell.
  void dockLiveFromFullPage(int roomId) {
    Get.until((route) => route.isFirst);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(openLive(roomId));
    });
  }

  @override
  void onClose() {
    _fsWorker?.dispose();
    currentEmbeddedVideoArgs = null;
    super.onClose();
  }
}
