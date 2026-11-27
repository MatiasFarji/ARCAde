typedef ArcaPointOfSaleOption = ({String id, String label});
typedef ArcaPointOfSaleSelection = ({String address, String activity});
typedef SelectArcaPointOfSale = Future<ArcaPointOfSaleSelection?> Function(
  List<ArcaPointOfSaleOption> addresses,
  List<ArcaPointOfSaleOption> activities,
);
