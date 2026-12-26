import 'package:flutter_test/flutter_test.dart';
import 'package:video_wallpaper_downloader/main.dart';

void main() {
  testWidgets('shows the Shorts link form and download action', (tester) async {
    await tester.pumpWidget(const ShortsDownloaderApp());

    expect(find.text('Shorts Saver'), findsOneWidget);
    expect(find.text('YouTube Shorts link'), findsOneWidget);
    expect(find.text('Download MP4'), findsOneWidget);
  });
}
