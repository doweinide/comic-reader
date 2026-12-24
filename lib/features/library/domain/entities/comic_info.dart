/// Read-only source metadata; never replaces a user's title or reading state.
class ComicInfo {
  const ComicInfo(this.fields);
  final Map<String, String> fields;

  String? operator [](String name) => fields[name];
}
