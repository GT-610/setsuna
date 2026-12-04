abstract final class GithubIds {
  static const author = 'GT-610';

  static const repository = 'setsuna';

  static const slug = '$author/$repository';

  static const repositoryUrl = 'https://github.com/$slug';

  static const issuesUrl = '$repositoryUrl/issues';

  static const contributors = <GhId>{};

  static const participants = <GhId>{};
}

typedef GhId = String;

extension GhIdX on GhId {
  String get url => 'https://github.com/$this';
}
