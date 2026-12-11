class CatalogDocRow {
  final String relation;
  final String candidates;
  final String scenarios;
  final List<String> configPaths;
  final List<String> policyIds;

  const CatalogDocRow({
    required this.relation,
    required this.candidates,
    required this.scenarios,
    required this.configPaths,
    required this.policyIds,
  });
}
