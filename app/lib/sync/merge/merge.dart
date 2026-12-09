/// Per-item merge rules (BUILD-PLAN §2.3). Pure functions, no I/O.
///
/// | Case                          | Rule                                     |
/// | ----------------------------- | ---------------------------------------- |
/// | Item on one side only         | Keep it                                  |
/// | Item on both sides            | Higher HLC wins, whole item              |
/// | Delete vs edit                | Higher HLC wins (a tombstone is an item) |
/// | Same HLC                      | Same edit: take the remote copy          |
/// | Unknown keys (newer format)   | Kept, even when the local edit wins      |
///
/// HLC stamps compare as plain strings (see `core/hlc.dart`). Journal
/// entries add one rule of their own: [mergeJournal].
library;

import '../codec/journal_codec.dart';
import '../codec/sync_doc.dart';

String? _stamp(Item? i) => i?['updatedAt'] as String?;

bool _wellFormed(Object? e) => e is Map && e['updatedAt'] is String;

/// The winner of [local] and [remote], either of which may be missing.
/// When the local edit wins, keys only the remote copy has are kept: they
/// come from a newer build and this one must not drop them.
Item? mergeItem(Item? local, Item? remote) {
  if (local == null) return remote;
  if (remote == null) return local;
  final l = _stamp(local)!, r = _stamp(remote)!;
  if (r.compareTo(l) >= 0) return remote;
  return {
    ...local,
    for (final e in remote.entries)
      if (!local.containsKey(e.key)) e.key: e.value,
  };
}

/// Merges two collections item by item (by `id`). Items without an `id`
/// or `updatedAt` are dropped. The result is in `id` order.
List<Item> mergeCollection(List<Item> local, List<Item> remote) {
  final byId = <String, Item>{};
  void add(Iterable<Item> items, {required bool isRemote}) {
    for (final i in items) {
      final id = i['id'];
      if (id is! String || !_wellFormed(i)) continue;
      final have = byId[id];
      byId[id] = isRemote ? mergeItem(have, i)! : mergeItem(i, have)!;
    }
  }

  add(local, isRemote: false);
  add(remote, isRemote: true);
  final ids = byId.keys.toList()..sort();
  return [for (final id in ids) byId[id]!];
}

/// Merges two `items` objects: collections by [mergeCollection], single
/// items by [mergeItem]; anything else (unknown shapes) keeps the remote
/// value when there is one.
Map<String, Object?> mergeItemMaps(
  Map<String, Object?> local,
  Map<String, Object?> remote,
) {
  final out = <String, Object?>{};
  for (final key in {...local.keys, ...remote.keys}) {
    final l = local[key], r = remote[key];
    if (!remote.containsKey(key)) {
      out[key] = l;
    } else if (!local.containsKey(key)) {
      out[key] = r;
    } else if (l is List && r is List) {
      out[key] = mergeCollection(_items(l), _items(r));
    } else if (_wellFormed(l) && _wellFormed(r)) {
      out[key] = mergeItem(
        (l as Map).cast<String, Object?>(),
        (r as Map).cast<String, Object?>(),
      );
    } else {
      out[key] = _wellFormed(l) && !_wellFormed(r) ? l : r;
    }
  }
  return out;
}

List<Item> _items(List l) => [
  for (final e in l)
    if (e is Map) e.cast<String, Object?>(),
];

/// Merges two decoded files of the same format. Header keys come from the
/// remote copy, then the local one for keys only it has; the higher
/// version number is kept.
SyncDoc mergeDocs(SyncDoc local, SyncDoc remote) => SyncDoc(
  format: remote.format,
  version: local.version > remote.version ? local.version : remote.version,
  header: {...local.header, ...remote.header},
  items: mergeItemMaps(local.items, remote.items),
);

/// Every item's stamp, keyed `collection/id` or `single`. Two docs with
/// equal indexes hold the same edits, whatever their formatting.
Map<String, String> stampIndex(SyncDoc doc) {
  final out = <String, String>{};
  doc.items.forEach((key, v) {
    if (v is List) {
      for (final i in _items(v)) {
        final id = i['id'];
        if (id is String && _wellFormed(i)) {
          out['$key/$id'] = i['updatedAt']! as String;
        }
      }
    } else if (_wellFormed(v)) {
      out[key] = (v as Map)['updatedAt']! as String;
    }
  });
  return out;
}

/// True when [a] and [b] hold exactly the same edits.
bool sameEdits(SyncDoc a, SyncDoc b) {
  final x = stampIndex(a), y = stampIndex(b);
  if (x.length != y.length) return false;
  for (final e in x.entries) {
    if (y[e.key] != e.value) return false;
  }
  return true;
}

/// The result of merging two versions of one journal entry.
class JournalMerge {
  const JournalMerge(this.winner, {this.keepAsCopy});

  /// The version that stays the day's entry.
  final JournalFile winner;

  /// The other version, when it must be kept as a conflict copy.
  final JournalFile? keepAsCopy;
}

/// Journal entries: the higher stamp wins, as for any item. But when both
/// sides changed the entry since [baseStamp] (the version both last agreed
/// on; null if there never was one) and the losing side has text the
/// winner doesn't, the loser is kept as a conflict copy so nothing typed is
/// lost. Unknown front matter from the remote copy is kept.
JournalMerge mergeJournal({
  required JournalFile? local,
  required JournalFile remote,
  required String? baseStamp,
}) {
  if (local == null || local.updatedAt == remote.updatedAt) {
    return JournalMerge(remote);
  }
  final localWins = local.updatedAt.compareTo(remote.updatedAt) > 0;
  final winner = localWins
      ? JournalFile(
          id: local.id,
          date: local.date,
          updatedAt: local.updatedAt,
          deviceId: local.deviceId,
          body: local.body,
          deletedAt: local.deletedAt,
          conflictOf: local.conflictOf,
          audio: local.audio,
          version: local.version > remote.version
              ? local.version
              : remote.version,
          unknown: {...remote.unknown, ...local.unknown},
        )
      : remote;
  final loser = localWins ? remote : local;
  final bothChanged =
      local.updatedAt != baseStamp && remote.updatedAt != baseStamp;
  final loserHasText =
      !loser.isDeleted &&
      loser.body.trim().isNotEmpty &&
      (winner.isDeleted || loser.body != winner.body);
  return JournalMerge(
    winner,
    keepAsCopy: bothChanged && loserHasText ? loser : null,
  );
}
