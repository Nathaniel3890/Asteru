import '../Model/Season.dart';

typedef SeasonListChange = ({String id, String? status});

/// The catalog and account that own a seasonal tab.
abstract class SeasonalView {
  const SeasonalView();

  bool get allowAdult;
  bool get excludeList => false;
  List<String> get genres;
  Stream<SeasonListChange> get changes;
  Future<SeasonPage> load(SeasonRequest request, bool refresh);
}
