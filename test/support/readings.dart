import 'package:collection/collection.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:minute/shared/widgets/readings.dart';

/// A line of [Readings] that says exactly [parts], wherever it breaks.
Finder findReadings(List<String> parts) => find.byWidgetPredicate(
  (widget) =>
      widget is Readings && const ListEquality<String>().equals(widget.parts, parts),
  description: 'readings $parts',
);
