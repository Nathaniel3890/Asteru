/// GPU budget for an opt-in Anime4K mode. Samples use mpv's cumulative VO
/// drop count, independent of the stream bitrate and decoder.
class AdaptiveShader {
  static const name = 'Asteru • Adaptive';
  static const full = [
    'Anime4K_Clamp_Highlights.glsl',
    'Anime4K_Restore_CNN_M.glsl',
    'Anime4K_Upscale_CNN_x2_M.glsl',
  ];
  static const levels = [
    full,
    ['Anime4K_Clamp_Highlights.glsl', 'Anime4K_Upscale_CNN_x2_M.glsl'],
    ['Anime4K_Clamp_Highlights.glsl'],
  ];
  int level = 0;
  int? _last;
  int _slow = 0;

  void pause() {
    _last = null;
    _slow = 0;
  }

  // Downshift only after two consecutive 3 s windows. No repeated
  // up/down switching during playback. Reselecting the preset resets it.
  bool sample(int? count) {
    final previous = _last;
    _last = count;
    if (previous == null || count == null || count - previous < 3) {
      _slow = 0;
      return false;
    }
    if (++_slow < 2 || level == levels.length - 1) return false;
    level++;
    pause();
    return true;
  }
}
