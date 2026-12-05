import 'package:flutter/material.dart';

/// The web image picker hands back a `blob:` URL, which the browser loads
/// directly. `dart:io` files do not exist on this platform.
ImageProvider memberImageProvider(String path) => NetworkImage(path);

Widget memberImageWidget(String path, {BoxFit fit = BoxFit.cover}) =>
    Image.network(path, fit: fit);
