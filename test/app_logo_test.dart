import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:kedaiqyu/widgets/app_logo.dart';

class _UnavailableAssets extends CachingAssetBundle {
  @override
  Future<ByteData> load(String key) async =>
      throw FlutterError('Missing asset');
}

void main() {
  testWidgets('AppLogo uses the official asset without cropping', (
    tester,
  ) async {
    await tester.pumpWidget(const MaterialApp(home: AppLogo(size: 48)));
    final image = tester.widget<Image>(find.byType(Image));
    expect((image.image as AssetImage).assetName, AppLogo.asset);
    expect(image.fit, BoxFit.contain);
    expect(image.width, 48);
    expect(image.height, 48);
  });

  testWidgets('AppLogo shows a branded fallback when an asset is unavailable', (
    tester,
  ) async {
    await tester.pumpWidget(
      MaterialApp(
        home: DefaultAssetBundle(
          bundle: _UnavailableAssets(),
          child: const AppLogo(size: 48),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byIcon(Icons.storefront_outlined), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
