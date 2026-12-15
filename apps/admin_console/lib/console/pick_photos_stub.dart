import 'dart:typed_data';

/// A picture the owner picked: its file name and bytes.
typedef PickedPhoto = ({String name, Uint8List bytes});

/// Outside the browser there is no file picker here.
Future<List<PickedPhoto>> pickPhotos() async => const [];
