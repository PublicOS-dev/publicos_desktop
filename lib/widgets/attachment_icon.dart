import 'dart:ui' show ImageFilter;

import 'package:flutter/material.dart';
import 'package:flutter_svg/flutter_svg.dart';

/// The composer's pictures: small coloured drawings of the real things. The
/// attachment row has a photo, a sheet, coins, a receipt, a card and a map; the
/// voice note button has a microphone, and a stop button while it records.
/// Drawn on a 48 grid. They keep their own colours in both themes.
enum AttachmentArt {
  image(
      '<g transform="rotate(9 30 22)">'
      '<rect x="14" y="7" width="29" height="30" rx="4" fill="#C9CEDA"/>'
      '</g>'
      '<g transform="rotate(-6 22 26)">'
      '<rect x="5" y="10" width="33" height="33" rx="4" fill="#fff"/>'
      '<rect x="8.500" y="13.500" width="26" height="22" rx="2" fill="#6FC3FF"/>'
      '<circle cx="27.500" cy="19.500" r="3.500" fill="#FFD75E"/>'
      '<path d="M8.500 32l8-9 6.500 7 3.500-3.500 8 7.500a2 2 0 0 1-2 1.500h-22a2 2 0 0 1-2-2z" fill="#2FAE7B"/>'
      '</g>'
  ),
  document(
      '<path d="M13 4h16l11 11v25a4 4 0 0 1-4 4H13a4 4 0 0 1-4-4V8a4 4 0 0 1 4-4z" fill="#fff"/>'
      '<path d="M29 4l11 11h-8a3 3 0 0 1-3-3z" fill="#B9C3D6"/>'
      '<rect x="14.500" y="11" width="9" height="4" rx="2" fill="#3F8CFF"/>'
      '<path d="M16 23h17M16 29.500h17M16 36h10" stroke="#A9B4C8" stroke-width="3" stroke-linecap="round"/>'
  ),
  send(
      '<circle cx="31" cy="19" r="13" fill="#A9B4C8"/>'
      '<circle cx="31" cy="17" r="13" fill="#E4E9F2"/>'
      '<circle cx="31" cy="17" r="9" stroke="#B9C3D6" stroke-width="2.200"/>'
      '<circle cx="19" cy="30.500" r="15" fill="#C97F12"/>'
      '<circle cx="19" cy="28" r="15" fill="#FFC53D"/>'
      '<path d="M13.500 33.500l11-11M15.500 22.500h9v9" stroke="#7A4B00" stroke-width="3.400" stroke-linecap="round" stroke-linejoin="round"/>'
  ),
  request(
      '<path d="M11 4h22a4 4 0 0 1 4 4v36l-5-3.700-5 3.700-5-3.700-5 3.700-5-3.700L7 44V8a4 4 0 0 1 4-4z" fill="#fff"/>'
      '<path d="M14 13h16M14 20h16M14 27h7" stroke="#A9B4C8" stroke-width="3" stroke-linecap="round"/>'
      '<circle cx="33" cy="32.500" r="11" fill="#C97F12"/>'
      '<circle cx="33" cy="31" r="11" fill="#FFC53D"/>'
      '<path d="M33 25.500v10M28.500 31.500l4.500 4.500 4.500-4.500" stroke="#7A4B00" stroke-width="3" stroke-linecap="round" stroke-linejoin="round"/>'
  ),
  contact(
      '<rect x="4" y="9" width="40" height="32" rx="5" fill="#C9CEDA"/>'
      '<rect x="4" y="7" width="40" height="32" rx="5" fill="#fff"/>'
      '<path d="M4 12a5 5 0 0 1 5-5h30a5 5 0 0 1 5 5v1H4z" fill="#FF7FA6"/>'
      '<rect x="9" y="17.500" width="15" height="16" rx="5.500" fill="#FFD9E4"/>'
      '<circle cx="16.500" cy="23" r="3.200" fill="#E0457B"/>'
      '<path d="M10.800 32c.7-3 2.900-4.500 5.700-4.500s5 1.500 5.700 4.500a5 5 0 0 1-3.200 1.500h-5a5 5 0 0 1-3.200-1.500z" fill="#E0457B"/>'
      '<path d="M29.500 21.500h9M29.500 28.500h6" stroke="#A9B4C8" stroke-width="3" stroke-linecap="round"/>'
  ),
  location(
      '<path d="M5 20l12.500-4 13 4L43 16v23l-12.500 4-13-4L5 43z" fill="#8FDDB0"/>'
      '<path d="M17.500 16l13 4v23l-13-4z" fill="#5FC58E"/>'
      '<path d="M5 34c8-5 14 1 21-3s10-4 17-3" stroke="#fff" stroke-width="3"/>'
      '<path d="M25 33c-6.500-6.500-10.500-11.500-10.500-17.500a10.500 10.500 0 0 1 21 0C35.500 21.500 31.500 26.500 25 33z" fill="#F0483E"/>'
      '<circle cx="25" cy="15" r="4.200" fill="#fff"/>'
  ),
  mic(
      '<path d="M8.500 21v1.500a15.500 15.500 0 0 0 31 0V21M24 38v6.500" stroke="#A9B4C8" stroke-width="4.600" stroke-linecap="round"/>'
      '<rect x="14" y="2" width="20" height="30.500" rx="10" fill="#F0483E"/>'
      '<path d="M14 18v-6a10 10 0 0 1 20 0v6z" fill="#fff"/>'
      '<path d="M20 12.500h8" stroke="#A9B4C8" stroke-width="3" stroke-linecap="round"/>'
  ),
  stop(
      '<circle cx="24" cy="26" r="19" fill="#B32C24"/>'
      '<circle cx="24" cy="23.500" r="19" fill="#F0483E"/>'
      '<rect x="16.500" y="16" width="15" height="15" rx="3.500" fill="#fff"/>'
  );

  const AttachmentArt(this._shapes);
  final String _shapes;

  String get svg =>
      '<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 48 48" fill="none">'
      '$_shapes</svg>';
}

class AttachmentIcon extends StatelessWidget {
  final AttachmentArt art;
  final double size;

  const AttachmentIcon(this.art, {super.key, this.size = 42});

  @override
  Widget build(BuildContext context) {
    final picture = SvgPicture.string(art.svg, width: size, height: size);
    if (Theme.of(context).brightness == Brightness.dark) return picture;
    // White paper on a light page needs an edge: a soft shadow of the shape.
    return Stack(
      children: [
        Transform.translate(
          offset: const Offset(0, 1),
          child: ImageFiltered(
            imageFilter: ImageFilter.blur(sigmaX: 1.5, sigmaY: 1.5),
            child: SvgPicture.string(
              art.svg,
              width: size,
              height: size,
              colorFilter:
                  const ColorFilter.mode(Color(0x61141E3C), BlendMode.srcIn),
            ),
          ),
        ),
        picture,
      ],
    );
  }
}
