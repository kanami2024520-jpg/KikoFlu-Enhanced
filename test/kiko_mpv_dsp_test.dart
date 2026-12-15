import 'package:flutter_test/flutter_test.dart';
import 'package:just_audio_media_kit/src/kiko_mpv_dsp.dart';

void main() {
  test('returns empty chain when disabled', () {
    expect(buildKikoMpvAudioFilter({'enabled': false}), '');
  });

  test('builds parametric EQ, preamp, stereo width and limiter', () {
    final chain = buildKikoMpvAudioFilter({
      'enabled': true,
      'preamp': 3.0,
      'width': 1.5,
      'bands': [
        {'type': 0, 'frequency': 1000, 'q': 1.5, 'gain': 4.5},
        {'type': 1, 'frequency': 60, 'q': 1.0, 'gain': -2},
        {'type': 2, 'frequency': 8000, 'q': 1.0, 'gain': 2},
        {'type': 0, 'frequency': 250, 'q': 1.5, 'gain': 0},
      ],
    });
    expect(chain, startsWith('lavfi=['));
    expect(chain, endsWith(']'));
    expect(chain, contains('equalizer=f=1000:t=q:w=1.5:g=4.5'));
    expect(chain, contains('bass=f=60:t=q:w=1:g=-2'));
    expect(chain, contains('treble=f=8000:t=q:w=1:g=2'));
    expect(chain, isNot(contains('f=250')));
    expect(chain, contains('volume=3dB'));
    expect(chain, contains('extrastereo=m=1.5'));
    expect(chain, contains('alimiter=limit=0.891:level=disabled'));
  });
}
