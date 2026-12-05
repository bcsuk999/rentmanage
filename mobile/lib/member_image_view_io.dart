import 'dart:io';

import 'package:flutter/material.dart';

/// Native platforms read the picked image straight from disk.
ImageProvider memberImageProvider(String path) => FileImage(File(path));

Widget memberImageWidget(String path, {BoxFit fit = BoxFit.cover}) =>
    Image(image: memberImageProvider(path), fit: fit);
