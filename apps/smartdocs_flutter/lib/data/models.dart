/// Plain view models for the web app shell. The database contract lives in
/// supabase/migrations; these types only describe what the screens show.
library;

enum DocStatus { verified, review, uploading, failed }

enum IntakeSource { whatsapp, pc, phoneCamera }

class Workspace {
  const Workspace({
    required this.name,
    required this.kind,
    required this.activeSeats,
    required this.seatLimit,
  });

  final String name;
  final String kind; // 'company' or 'personal'
  final int activeSeats;
  final int seatLimit;
}

class PipelineStage {
  const PipelineStage({
    required this.label,
    required this.count,
    required this.note,
    this.needsUser = false,
  });

  final String label;
  final int count;
  final String note;
  final bool needsUser;
}

class Kpi {
  const Kpi({
    required this.label,
    required this.value,
    required this.note,
    required this.trend,
  });

  final String label;
  final String value;
  final String note;

  /// Seven relative values (0–100) for the small trend bars.
  final List<int> trend;
}

class IntakeItem {
  const IntakeItem({
    required this.fileName,
    required this.source,
    required this.sourceLabel,
    required this.filedAs,
    required this.confidence,
    required this.status,
  });

  final String fileName;
  final IntakeSource source;
  final String sourceLabel;
  final String filedAs;
  final int confidence; // 0–100
  final DocStatus status;
}

class Renewal {
  const Renewal({required this.title, required this.entity, required this.daysLeft});

  final String title;
  final String entity;
  final int daysLeft;
}

class ExtractedField {
  const ExtractedField({required this.label, required this.value, required this.confidence});

  final String label;
  final String value;
  final int confidence;
}

class ReviewItem {
  const ReviewItem({
    required this.id,
    required this.fileName,
    required this.sourceLabel,
    required this.suggestion,
    required this.confidence,
    required this.fields,
    required this.destination,
    required this.newName,
    this.restricted = false,
  });

  final String id;
  final String fileName;
  final String sourceLabel;
  final String suggestion;
  final int confidence;
  final List<ExtractedField> fields;
  final List<String> destination;
  final String newName;
  final bool restricted;

  /// Fields the reviewer should double-check before approving.
  List<ExtractedField> get weakFields =>
      fields.where((f) => f.confidence < 80).toList(growable: false);
}

class VaultFolder {
  const VaultFolder({required this.name, required this.depth, this.restricted = false});

  final String name;
  final int depth;
  final bool restricted;
}

class HistoryEvent {
  const HistoryEvent({required this.title, required this.detail, required this.when});

  final String title;
  final String detail;
  final String when;
}

class VaultDocument {
  const VaultDocument({
    required this.fileName,
    required this.entity,
    required this.docType,
    required this.expires,
    required this.status,
    required this.originalName,
    required this.size,
    required this.history,
  });

  final String fileName;
  final String entity;
  final String docType;
  final String expires;
  final DocStatus status;
  final String originalName;
  final String size;
  final List<HistoryEvent> history;
}
