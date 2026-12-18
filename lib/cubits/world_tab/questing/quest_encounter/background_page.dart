import 'package:flutter/material.dart';

class BackgroundPage extends StatelessWidget {
  const BackgroundPage(
      {super.key,
      required this.child,
      required this.zoneName,
      this.fit = BoxFit.fill});
  final BoxFit fit;
  final Widget child;
  final String zoneName;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: MediaQuery.of(context).size.width,
      height: MediaQuery.of(context).size.height,
      decoration: BoxDecoration(
        image: DecorationImage(
          image: AssetImage(
              'images/backgrounds/${zoneName.toLowerCase()}-encounter.png'),
          fit: fit,
          filterQuality: FilterQuality.low,
        ),
      ),
      child: child,
    );
  }
}
