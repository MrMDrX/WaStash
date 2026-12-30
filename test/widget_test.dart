import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:wastash/main.dart';
import 'package:wastash/repositories/status_repository.dart';

void main() {
  group('StatusFile', () {
    test('classifies by MIME type when available', () {
      const video = StatusFile(
        uri: 'content://media/external/downloads/1',
        name: 'whatsapp_status_1',
        mimeType: 'video/mp4',
      );
      const image = StatusFile(
        uri: 'content://media/external/downloads/2',
        name: 'whatsapp_status_2',
        mimeType: 'image/jpeg',
      );
      expect(video.isVideo, isTrue);
      expect(image.isImage, isTrue);
    });

    test('falls back to the file name extension', () {
      expect(StatusRepository.isVideoName('VID-20260101-WA0001.mp4'), isTrue);
      expect(StatusRepository.isVideoName('clip.WEBM'), isTrue);
      expect(StatusRepository.isImageName('IMG-20260101-WA0001.jpg'), isTrue);
      expect(StatusRepository.isImageName('sticker.gif'), isTrue);
      expect(StatusRepository.isVideoName('IMG-20260101-WA0001.jpg'), isFalse);
    });

    test('parses native media maps', () {
      final file = StatusFile.fromMap({
        'uri': 'content://x/1',
        'name': 'a.mp4',
        'mimeType': 'video/mp4',
        'lastModified': 123,
      });
      expect(file.name, 'a.mp4');
      expect(file.lastModified, 123);
      expect(file.isVideo, isTrue);
    });
  });

  testWidgets('shows onboarding on first launch', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(const MyApp(firstLaunch: true));
    await tester.pump();
    expect(find.text('Welcome to WaStash!'), findsOneWidget);
  });

  testWidgets('shows the status saver after onboarding', (tester) async {
    SharedPreferences.setMockInitialValues({'hasCompletedOnboarding': true});
    await tester.pumpWidget(const MyApp());
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Status Saver'), findsOneWidget);
  });
}
