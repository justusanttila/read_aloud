/// Which English a voice speaks. The two have their own dictionaries, as
/// many words sound different in them.
enum EnglishAccent {
  american('us'),
  british('gb');

  const EnglishAccent(this.asset);

  /// What the names of its files start with.
  final String asset;
}
