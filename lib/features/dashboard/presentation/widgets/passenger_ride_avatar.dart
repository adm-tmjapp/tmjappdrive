import 'package:flutter/material.dart';

class PassengerRideAvatar extends StatelessWidget {
  const PassengerRideAvatar({
    super.key,
    required this.photoUrl,
    required this.borderColor,
    this.size = 64,
    this.radius = 999,
    this.fallbackSize = 32,
  });

  final String? photoUrl;
  final Color borderColor;
  final double size;
  final double radius;
  final double fallbackSize;

  @override
  Widget build(BuildContext context) {
    final url = photoUrl?.trim();
    final fallback = Icon(
      Icons.person_rounded,
      color: Colors.white,
      size: fallbackSize,
    );

    return Container(
      width: size,
      height: size,
      foregroundDecoration: BoxDecoration(
        borderRadius: BorderRadius.circular(radius),
        border: Border.all(color: borderColor, width: 2),
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(radius),
        child: ColoredBox(
          color: const Color(0xFF1B2030),
          child:
              url == null || url.isEmpty
                  ? fallback
                  : Image.network(
                    url,
                    fit: BoxFit.cover,
                    excludeFromSemantics: true,
                    errorBuilder: (_, _, _) => fallback,
                  ),
        ),
      ),
    );
  }
}
