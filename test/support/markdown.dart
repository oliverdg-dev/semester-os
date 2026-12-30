/// Lines of [doc] under [heading] (the whole line, such as `## 8. Warnings`),
/// up to the next heading of the same or a higher level. Throws when there is
/// no such heading, so a renamed section never passes with nothing checked.
String markdownSection(String doc, String heading) {
  final level = heading.indexOf(' ');
  final lines = doc.split('\n');
  final start = lines.indexWhere((l) => l.trimRight() == heading);
  if (start < 0) throw StateError('no heading "$heading"');
  final next = RegExp('^#{1,$level} ');
  return lines.skip(start + 1).takeWhile((l) => !next.hasMatch(l)).join('\n');
}
