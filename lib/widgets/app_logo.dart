import 'package:flutter/material.dart';

class AppLogo extends StatelessWidget {
  const AppLogo({super.key, required this.size});

  final double size;
  static const asset = 'assets/images/app_logo.png';

  @override
  Widget build(BuildContext context) {
    return Image.asset(
      asset,
      width: size,
      height: size,
      fit: BoxFit.contain,
      semanticLabel: 'Logo KedaiQyu',
      errorBuilder: (_, _, _) => SizedBox.square(
        dimension: size,
        child: Icon(
          Icons.storefront_outlined,
          size: size * 0.65,
          color: Theme.of(context).colorScheme.primary,
          semanticLabel: 'KedaiQyu',
        ),
      ),
    );
  }
}
