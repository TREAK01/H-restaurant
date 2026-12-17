class Part {
  const Part(this.name, this.amount, {this.unit = 'g', this.seasoning = false});
  final String name, unit;
  final int? amount;
  final bool seasoning;
  String get label => amount == null ? '适量' : '${decimal(amount!)} $unit';
}

String decimal(int n) =>
    (n / 1000).toString().replaceFirst(RegExp(r'\.0$'), '');

class Recipe {
  const Recipe(
    this.id,
    this.revision,
    this.title,
    this.category,
    this.parts, {
    this.individual = false,
    this.image,
    this.instructions = '',
    this.notes = '',
    this.version = 1,
  });
  final String id, revision, title, category, instructions, notes;
  final String? image;
  final int version;
  final List<Part> parts;
  final bool individual;
  Recipe published(String key, int number) => Recipe(
    key,
    '$key-$number',
    title,
    category,
    List.unmodifiable(parts),
    individual: individual,
    image: image,
    instructions: instructions,
    notes: notes,
    version: number,
  );
  bool matches(String text) => [
    title,
    ...parts.map((p) => p.name),
  ].any((s) => s.toLowerCase().contains(text.trim().toLowerCase()));
}

class Serving {
  const Serving(this.recipe, this.halves, [this.note = '']);
  final Recipe recipe;
  final int halves;
  final String note;
  @override
  bool operator ==(Object other) =>
      other is Serving &&
      other.recipe.revision == recipe.revision &&
      other.halves == halves &&
      other.note == note;
  @override
  int get hashCode => Object.hash(recipe.revision, halves, note);
}

typedef Basket = Map<String, Serving>;
