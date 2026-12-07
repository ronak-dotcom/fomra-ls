import 'dart:async';

import 'package:connectivity_plus/connectivity_plus.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/widgets.dart' show AppLifecycleListener;
import 'package:http/http.dart' show ClientException;
import 'package:supabase_flutter/supabase_flutter.dart'
    show AuthRetryableFetchException, PostgrestException, StorageException;
import 'package:intl/intl.dart';

import '../models/land_lead.dart';
import '../models/land_lead_meeting.dart';
import '../models/land_lead_site_visit.dart';
import '../models/lead_drop_reason.dart';
import '../models/owner_profile.dart';
import '../models/red_flags.dart';
import '../screens/task_management/task_management_screen.dart' as tasks;
import 'app_store.dart';
import 'auth_service.dart';
import 'error_log_service.dart';
import 'land_lead_meeting_service.dart';
import 'land_lead_service.dart';
import 'land_lead_site_visit_service.dart';
import 'lead_drop_approval_service.dart';
import 'lead_follow_up_service.dart';
import 'lead_review_service.dart';
import 'notifications_service.dart';
import 'offline_queue_store.dart';
import 'red_flag_service.dart';
import 'voice_note_service.dart';

/// Watches connectivity and drains the offline outbox when the network returns.
class OfflineSyncService extends ChangeNotifier {
  OfflineSyncService._();
  static final instance = OfflineSyncService._();

  StreamSubscription<List<ConnectivityResult>>? _sub;
  Timer? _retryTimer;
  AppLifecycleListener? _lifecycle;
  bool _online = true;
  bool _syncing = false;
  int _pending = 0;
  int _failed = 0;
  String? _lastSyncMessage;

  /// After this many failed tries a queued item is shown as "couldn't
  /// upload" (it keeps retrying).
  static const failedAfterAttempts = 3;

  bool get isOnline => _online;
  bool get isSyncing => _syncing;
  int get pendingCount => _pending;

  /// Queued items the server refused (not just waiting for signal); they
  /// wait for the person to retry or discard them.
  int get failedCount => _failed;
  String? get lastSyncMessage => _lastSyncMessage;

  /// Whether [e] means "no / weak network" (so the save should be queued),
  /// as opposed to the server refusing it (shown to the user instead).
  static bool isNetworkError(Object e) {
    if (e is TimeoutException || e is ClientException) return true;
    if (e is AuthRetryableFetchException) return true;
    if (e is PostgrestException) {
      // A refusal from the database has a code; a failed fetch has none.
      final code = e.code ?? '';
      return code.isEmpty ||
          e.message.contains('Failed to fetch') ||
          e.message.contains('NetworkError');
    }
    final text = e.toString();
    return text.contains('SocketException') ||
        text.contains('Failed to fetch') ||
        text.contains('XMLHttpRequest error') ||
        text.contains('NetworkError') ||
        text.contains('Connection closed') ||
        text.contains('Connection refused');
  }

  Future<void> start() async {
    await _refreshConnectivity();
    await refreshPendingCount();
    // Upload anything queued on an earlier visit straight away, then keep
    // trying every minute while something waits, and whenever the app comes
    // back to the screen — not only when the phone reports "back online".
    if (_pending > 0) unawaited(syncNow());
    _retryTimer?.cancel();
    _retryTimer = Timer.periodic(const Duration(minutes: 1), (_) {
      if (_pending > 0 && !_syncing) unawaited(syncNow());
    });
    _lifecycle?.dispose();
    _lifecycle = AppLifecycleListener(onResume: () {
      if (_pending > 0 && !_syncing) unawaited(syncNow());
    });
    _sub?.cancel();
    _sub = Connectivity().onConnectivityChanged.listen((results) async {
      final next = results.any((r) => r != ConnectivityResult.none);
      final wasOffline = !_online;
      _online = next;
      notifyListeners();
      if (wasOffline && _online) {
        await syncNow();
      }
    });
  }

  Future<void> disposeService() async {
    await _sub?.cancel();
    _sub = null;
    _retryTimer?.cancel();
    _retryTimer = null;
    _lifecycle?.dispose();
    _lifecycle = null;
  }

  Future<void> _refreshConnectivity() async {
    try {
      final results = await Connectivity().checkConnectivity();
      _online = results.any((r) => r != ConnectivityResult.none);
    } catch (_) {
      _online = true;
    }
    notifyListeners();
  }

  Future<void> refreshPendingCount() async {
    _pending = await OfflineQueueStore.pendingCount;
    try {
      _failed = (await OfflineQueueStore.load()).where((o) => o.refused).length;
    } catch (_) {}
    notifyListeners();
  }

  /// Everything kept on the phone (waiting and refused), oldest first.
  Future<List<OfflineOp>> queued() => OfflineQueueStore.load();

  /// Tries a refused item again (after the person has sorted the cause).
  Future<void> retry(String opId) async {
    final ops = await OfflineQueueStore.load();
    for (final o in ops) {
      if (o.id == opId) {
        o.refused = false;
        o.attempts = 0;
        o.lastError = null;
        await OfflineQueueStore.update(o);
      }
    }
    await refreshPendingCount();
    unawaited(syncNow());
  }

  /// Throws away an item kept on the phone.
  Future<void> discard(String opId) async {
    await OfflineQueueStore.remove(opId);
    await refreshPendingCount();
  }

  // ── Field actions: save now, or keep on the phone ──────────────────────

  /// Runs [online] now. With no signal, or when the network fails or is too
  /// slow, keeps [payload] (and [photos]) on the phone instead, to be done
  /// the same way once signal returns. Returns true when saved now, false
  /// when kept for later. A refusal from the server (not the signal) is
  /// rethrown for the screen to show.
  ///
  /// [payload] must carry what replaying needs ('lead_id', and an 'id' for
  /// new records, so a save that half went through is not made twice).
  Future<bool> runOrQueue({
    required OfflineOpType type,
    required String label,
    required Map<String, dynamic> payload,
    List<Uint8List> photos = const [],
    required Future<void> Function() online,
    Duration timeout = const Duration(seconds: 25),
  }) async {
    if (_online) {
      try {
        await online().timeout(timeout);
        return true;
      } catch (e) {
        if (!isNetworkError(e)) rethrow;
      }
    }
    final blobIds = <String>[
      for (final p in photos) await OfflineQueueStore.putBlob(p, ext: 'jpg'),
    ];
    await OfflineQueueStore.enqueue(OfflineOp(
      id: 'op_${DateTime.now().microsecondsSinceEpoch}',
      type: type,
      createdAt: DateTime.now().toUtc(),
      payload: {
        ...payload,
        'label': label,
        'by': AuthService.instance.currentUser?.fullName ?? '',
      },
      blobIds: blobIds,
    ));
    await refreshPendingCount();
    return false;
  }

  /// A refusal from the server: retrying won't help until something
  /// changes (e.g. the lead was dropped meanwhile, so its stage is locked).
  static bool isRefusal(Object e) {
    if (e is PostgrestException) {
      // Database errors carry a 5-character SQLSTATE (23505, 42501, P0001…);
      // PGRST… codes are the API's own (an expired login, …), retried.
      return RegExp(r'^[0-9A-Z]{5}$').hasMatch(e.code ?? '');
    }
    if (e is StorageException) {
      return e.statusCode == '400' || e.statusCode == '403';
    }
    return e is StateError || e is ArgumentError;
  }

  static String reasonOf(Object e) {
    if (e is PostgrestException) return e.message;
    if (e is StateError) return e.message;
    return e.toString().replaceFirst('Exception: ', '');
  }

  /// Tells management an entry made with no signal could not be saved.
  Future<void> _tellManagement(OfflineOp op) async {
    try {
      final by = (op.payload['by'] as String? ?? '').trim();
      final lead = op.leadId;
      await NotificationsService.create(
        audience: 'management',
        type: 'offline_refused',
        title: 'Entry made offline was not saved',
        message: '${by.isEmpty ? 'Someone' : by} recorded "${op.label}" on '
            '${DateFormat('d MMM, h:mm a').format(op.createdAt.toLocal())} '
            'with no signal. When it uploaded it was refused: '
            '${op.lastError ?? 'unknown reason'}.',
        leadId: lead == null || lead.startsWith('offline_') ? null : lead,
      );
    } catch (_) {}
  }

  /// [clientRef] is the Add Lead form's tag for this save; the upload uses
  /// it so a save that half-went-through can't create a duplicate.
  Future<void> enqueueCreateLead({
    required LandLead lead,
    List<Uint8List> photoBytes = const [],
    String? clientRef,
  }) async {
    final blobIds = <String>[];
    for (final bytes in photoBytes) {
      blobIds.add(await OfflineQueueStore.putBlob(bytes, ext: 'jpg'));
    }
    final tempId = lead.leadId.isNotEmpty
        ? lead.leadId
        : 'offline_${DateTime.now().millisecondsSinceEpoch}';
    final offlineLead = lead.copyWith();
    // Preserve temp id in payload — LandLead.leadId is final via constructor.
    await OfflineQueueStore.enqueue(OfflineOp(
      id: 'op_${DateTime.now().microsecondsSinceEpoch}',
      type: OfflineOpType.createLead,
      createdAt: DateTime.now().toUtc(),
      payload: {
        'temp_id': tempId,
        if (clientRef != null) 'client_ref': clientRef,
        'lead': _leadToMap(offlineLead, overrideId: tempId),
      },
      blobIds: blobIds,
    ));
    AppStore.instance.addLead(_leadFromMap(
      _leadToMap(offlineLead, overrideId: tempId),
    ));
    await refreshPendingCount();
  }

  Future<void> enqueueUpdateLead({
    required LandLead lead,
    List<Uint8List> photoBytes = const [],
  }) async {
    final blobIds = <String>[];
    for (final bytes in photoBytes) {
      blobIds.add(await OfflineQueueStore.putBlob(bytes, ext: 'jpg'));
    }
    await OfflineQueueStore.enqueue(OfflineOp(
      id: 'op_${DateTime.now().microsecondsSinceEpoch}',
      type: OfflineOpType.updateLead,
      createdAt: DateTime.now().toUtc(),
      payload: {'lead': _leadToMap(lead)},
      blobIds: blobIds,
    ));
    AppStore.instance.replaceLead(lead);
    await refreshPendingCount();
  }

  Future<void> enqueuePhoto({
    required String leadId,
    required Uint8List bytes,
  }) async {
    final blobId = await OfflineQueueStore.putBlob(bytes, ext: 'jpg');
    await OfflineQueueStore.enqueue(OfflineOp(
      id: 'op_${DateTime.now().microsecondsSinceEpoch}',
      type: OfflineOpType.uploadPhoto,
      createdAt: DateTime.now().toUtc(),
      payload: {'lead_id': leadId},
      blobIds: [blobId],
    ));
    await refreshPendingCount();
  }

  Future<void> enqueueVoiceNote({
    required String leadId,
    required Uint8List bytes,
    required int durationMs,
    String transcript = '',
    String topic = '',
    String ext = 'm4a',
  }) async {
    final blobId = await OfflineQueueStore.putBlob(bytes, ext: ext);
    await OfflineQueueStore.enqueue(OfflineOp(
      id: 'op_${DateTime.now().microsecondsSinceEpoch}',
      type: OfflineOpType.uploadVoiceNote,
      createdAt: DateTime.now().toUtc(),
      payload: {
        'lead_id': leadId,
        'duration_ms': durationMs,
        'transcript': transcript,
        'topic': topic,
        'ext': ext,
      },
      blobIds: [blobId],
    ));
    await refreshPendingCount();
  }

  Future<void> enqueueCreateTask({
    required String title,
    required String description,
    required String module,
    required List<String> assignedTo,
    required DateTime dueDate,
    required tasks.TaskPriority priority,
  }) async {
    final local = tasks.Task(
      id: 'offline_task_${DateTime.now().millisecondsSinceEpoch}',
      title: title,
      description: description,
      module: module,
      assignedTo: assignedTo,
      dueDate: dueDate,
      priority: priority,
      status: tasks.TaskStatus.todo,
      createdAt: DateTime.now(),
    );
    tasks.sharedTasks.insert(0, local);
    await OfflineQueueStore.enqueue(OfflineOp(
      id: 'op_${DateTime.now().microsecondsSinceEpoch}',
      type: OfflineOpType.createTask,
      createdAt: DateTime.now().toUtc(),
      payload: {
        'id': local.id,
        'title': title,
        'description': description,
        'module': module,
        'assigned_to': assignedTo,
        'due_date': dueDate.toIso8601String(),
        'priority': priority.name,
      },
    ));
    await refreshPendingCount();
  }

  /// Drain the queue. Safe to call repeatedly.
  Future<int> syncNow() async {
    if (_syncing) return 0;
    await _refreshConnectivity();
    if (!_online) {
      _lastSyncMessage = 'Still offline — changes stay queued.';
      notifyListeners();
      return 0;
    }

    _syncing = true;
    notifyListeners();
    var synced = 0;
    try {
      // The login token may have expired while there was no signal.
      if (!await AuthService.instance.ensureLiveSession()) {
        _lastSyncMessage = 'Waiting to reconnect your login — will retry.';
        return 0;
      }
      // Oldest first, re-read each time: uploading a lead made offline
      // renames the ops that point at its temporary id.
      var paused = false;
      final tried = <String>{};
      while (true) {
        final ops = await OfflineQueueStore.load();
        final op = ops
            .where((o) => !o.refused && !tried.contains(o.id))
            .firstOrNull;
        if (op == null) break;
        tried.add(op.id);
        try {
          await _process(op);
          await OfflineQueueStore.remove(op.id);
          synced++;
        } catch (e, st) {
          op.attempts += 1;
          op.lastError = reasonOf(e);
          final refused = !isNetworkError(e) &&
              (isRefusal(e) || op.attempts >= failedAfterAttempts);
          op.refused = refused;
          await OfflineQueueStore.update(op);
          if (!isNetworkError(e)) {
            unawaited(ErrorLogService.capture(
              e,
              stack: st,
              action: 'offline_sync_${op.type.name}',
              source: 'offline_sync',
              message: 'Queued ${op.type.name} ${refused ? 'refused' : 'failed'} '
                  '(try ${op.attempts}): ${e.toString()}',
            ));
          }
          if (refused) {
            // Set aside with its reason; the rest carries on.
            unawaited(_tellManagement(op));
            continue;
          }
          // No signal again (or a hiccup): stop, keeping the order.
          paused = true;
          break;
        }
      }
      _lastSyncMessage = synced > 0
          ? 'Synced $synced queued change(s).'
          : (paused ? 'Sync paused — will retry.' : 'Nothing to sync.');
    } finally {
      _syncing = false;
      await refreshPendingCount();
    }
    return synced;
  }

  Future<void> _process(OfflineOp op) async {
    switch (op.type) {
      case OfflineOpType.createLead:
        await _syncCreateLead(op);
      case OfflineOpType.updateLead:
        await _syncUpdateLead(op);
      case OfflineOpType.uploadPhoto:
        await _syncPhoto(op);
      case OfflineOpType.uploadVoiceNote:
        await _syncVoice(op);
      case OfflineOpType.createTask:
        // Tasks remain local (sharedTasks); mark as synced by removing op.
        // Persist note is already in sharedTasks from enqueue.
        break;
      case OfflineOpType.siteVisit:
        await _syncSiteVisit(op);
      case OfflineOpType.meeting:
        await _syncMeeting(op);
      case OfflineOpType.review:
        await _syncReview(op);
      case OfflineOpType.followUp:
        await _syncFollowUp(op);
      case OfflineOpType.note:
        await _syncNote(op);
      case OfflineOpType.stageChange:
        await _syncStageChange(op);
    }
  }

  /// Inserts a record that carries its own id: when an earlier try went
  /// through but the reply was lost, the copy is refused as a duplicate
  /// (23505) — it is already saved, so that counts as done.
  static Future<void> _once(Future<void> Function() insert) async {
    try {
      await insert();
    } on PostgrestException catch (e) {
      if (e.code == '23505') return;
      rethrow;
    }
  }

  Future<List<Uint8List>> _blobs(OfflineOp op) async => [
        for (final id in op.blobIds)
          if (await OfflineQueueStore.getBlob(id) case final b?) b,
      ];

  DateTime _at(OfflineOp op, String key) =>
      DateTime.tryParse(op.payload[key] as String? ?? '')?.toLocal() ??
      op.createdAt.toLocal();

  Future<void> _syncSiteVisit(OfflineOp op) async {
    final leadId = op.leadId!;
    await _once(() async {
      await LandLeadSiteVisitService.markDone(
        leadId: leadId,
        visitedAt: _at(op, 'visited_at'),
        visitType: LandLeadSiteVisitType.values.byName(
            op.payload['visit_type'] as String? ?? 'employee'),
        id: op.payload['id'] as String?,
      );
    });
    // What was near the land (each answer has its own id: no doubles).
    final flags = [
      for (final r in (op.payload['red_flags'] as List? ?? const []))
        if (r is Map)
          if (RedFlagAnswer.fromRow(Map<String, dynamic>.from(r)) case final a?)
            a,
    ];
    await RedFlagService.saveAnswers(flags);
    final photos = await _blobs(op);
    if (photos.isNotEmpty) {
      final urls = await LandLeadService.addSitePhotos(leadId, photos,
          nameTag: op.payload['photo_tag'] as String? ?? op.id);
      final lead =
          AppStore.instance.leads.where((l) => l.leadId == leadId).firstOrNull;
      if (lead != null && urls.isNotEmpty) {
        AppStore.instance.replaceLead(
            lead.copyWith(sitePhotoUrls: urls, sitePhotoUrl: urls.first));
      }
    }
  }

  Future<void> _syncMeeting(OfflineOp op) async {
    final p = op.payload;
    final leadId = op.leadId!;
    await _once(() async {
      await LandLeadMeetingService.create(
        leadId: leadId,
        metAt: _at(op, 'met_at'),
        duration: p['duration'] as String? ?? '',
        notes: p['notes'] as String? ?? '',
        attendeeTypes: [
          for (final t in (p['attendee_types'] as List? ?? const [])) '$t',
        ],
        managementPresent: p['management_present'] as bool? ?? false,
        peopleMet: [
          for (final m in (p['people_met'] as List? ?? const []))
            PersonMet.fromJson(Map<String, dynamic>.from(m as Map)),
        ],
        id: p['id'] as String?,
        markTopPriority: p['top_priority'] as bool? ?? false,
      );
    });
    final owners = p['owners'] as Map?;
    if (owners != null) {
      final primary =
          OwnerContact.fromJson(Map<String, dynamic>.from(owners['primary'] as Map));
      final others = [
        for (final o in (owners['others'] as List? ?? const []))
          OwnerContact.fromJson(Map<String, dynamic>.from(o as Map)),
      ];
      await LandLeadService.updateOwners(leadId, primary: primary, others: others);
      AppStore.instance.patchOwners(leadId, primary: primary, others: others);
    }
    final profile = p['profile'] as Map?;
    if (profile != null) {
      final v = OwnerProfileValues(
        type: profile['type'] as String? ?? '',
        profession: profile['profession'] as String? ?? '',
        lives: profile['lives'] as String? ?? '',
        town: profile['town'] as String? ?? '',
        decision: profile['decision'] as String? ?? '',
      );
      await LandLeadService.updateOwnerProfile(leadId, v);
      AppStore.instance.patchOwnerProfile(leadId, v);
    }
  }

  Future<void> _syncReview(OfflineOp op) async {
    final p = op.payload;
    await _once(() async {
      await LeadReviewService.create(
        leadId: op.leadId!,
        notes: p['notes'] as String? ?? '',
        nextReviewDate: DateTime.tryParse(p['next_review_date'] as String? ?? ''),
        id: p['id'] as String?,
        reviewedAt: _at(op, 'reviewed_at'),
      );
    });
  }

  Future<void> _syncFollowUp(OfflineOp op) async {
    final p = op.payload;
    await _once(() async {
      await LeadFollowUpService.create(
        leadId: op.leadId!,
        title: p['title'] as String? ?? '',
        remindAt: _at(op, 'remind_at'),
        notes: p['notes'] as String? ?? '',
        id: p['id'] as String?,
      );
    });
  }

  Future<void> _syncNote(OfflineOp op) async {
    final leadId = op.leadId!;
    final notes = await LandLeadService.appendNote(
        leadId, op.payload['entry'] as String? ?? '');
    final lead =
        AppStore.instance.leads.where((l) => l.leadId == leadId).firstOrNull;
    if (lead != null) AppStore.instance.replaceLead(lead.copyWith(notes: notes));
  }

  Future<void> _syncStageChange(OfflineOp op) async {
    final p = op.payload;
    final leadId = op.leadId!;
    final status = parseLeadStatus(p['status'] as String?);
    switch (p['mode'] as String? ?? 'status') {
      case 'hold':
        final updated = await LandLeadService.setOnHold(
          leadId: leadId,
          reason: p['hold_reason'] as String? ?? '',
          expectedResume:
              DateTime.tryParse(p['expected_resume'] as String? ?? ''),
        );
        AppStore.instance.replaceLead(updated);
      case 'resume':
        final updated =
            await LandLeadService.clearOnHold(leadId, targetStatus: status);
        AppStore.instance.replaceLead(updated);
      case 'drop':
        await LeadDropApprovalService.submit(
          leadId: leadId,
          reason: LeadDropReason.fromJson(
              Map<String, dynamic>.from(p['reason'] as Map)),
          notes: p['notes'] as String? ?? '',
        );
      default:
        // The server holds the lock: a lead dropped / signed meanwhile
        // refuses the change, and the person and management are told.
        await LandLeadService.updateStatus(leadId, status);
    }
  }

  Future<void> _syncCreateLead(OfflineOp op) async {
    final map = Map<String, dynamic>.from(op.payload['lead'] as Map);
    final tempId = op.payload['temp_id'] as String? ?? map['lead_id'] as String;
    final photos = <Uint8List>[];
    for (final id in op.blobIds) {
      final b = await OfflineQueueStore.getBlob(id);
      if (b != null) photos.add(b);
    }
    final draft = _leadFromMap(map);
    final created = await LandLeadService.create(
      draft,
      sitePhotoBytes: photos,
      // Older queue entries have no tag; the op id still de-duplicates
      // retries of this upload.
      clientRef: op.payload['client_ref'] as String? ?? op.id,
    );
    AppStore.instance.removeLead(tempId);
    AppStore.instance.addLead(created);
    // Visits, meetings … logged on it offline now point at its real id.
    await OfflineQueueStore.renameLead(tempId, created.leadId);
  }

  Future<void> _syncUpdateLead(OfflineOp op) async {
    final map = Map<String, dynamic>.from(op.payload['lead'] as Map);
    final photos = <Uint8List>[];
    for (final id in op.blobIds) {
      final b = await OfflineQueueStore.getBlob(id);
      if (b != null) photos.add(b);
    }
    final lead = _leadFromMap(map);
    // Compare against the lead as stored on the server, so an edit made
    // offline goes through the same approval rule as an online one —
    // without `previous`, update() writes every core field directly.
    final previous = await LandLeadService.getById(lead.leadId);
    final updated = await LandLeadService.update(
      lead,
      sitePhotoBytes: photos,
      previous: previous,
    );
    AppStore.instance.replaceLead(updated);
  }

  Future<void> _syncPhoto(OfflineOp op) async {
    final leadId = op.payload['lead_id'] as String;
    final lead = AppStore.instance.leads
        .where((l) => l.leadId == leadId)
        .firstOrNull;
    if (lead == null) throw Exception('Lead $leadId not found for photo sync');
    final photos = <Uint8List>[];
    for (final id in op.blobIds) {
      final b = await OfflineQueueStore.getBlob(id);
      if (b != null) photos.add(b);
    }
    if (photos.isEmpty) return;
    // Photos only: passing the lead as its own previous state means no core
    // field is treated as changed, so none is rewritten.
    final updated = await LandLeadService.update(
      lead,
      sitePhotoBytes: photos,
      previous: lead,
    );
    AppStore.instance.replaceLead(updated);
  }

  Future<void> _syncVoice(OfflineOp op) async {
    final leadId = op.payload['lead_id'] as String;
    final durationMs = op.payload['duration_ms'] as int? ?? 0;
    final blobId = op.blobIds.firstOrNull;
    if (blobId == null) return;
    final bytes = await OfflineQueueStore.getBlob(blobId);
    if (bytes == null) return;
    await VoiceNoteService.uploadAndAttach(
      leadId: leadId,
      bytes: bytes,
      durationMs: durationMs,
      transcript: op.payload['transcript'] as String? ?? '',
      topic: op.payload['topic'] as String? ?? '',
      ext: op.payload['ext'] as String? ?? 'm4a',
    );
  }

  static Map<String, dynamic> _leadToMap(
    LandLead lead, {
    String? overrideId,
  }) =>
      {
        'lead_id': overrideId ?? lead.leadId,
        'lead_name': lead.leadName,
        'lead_name_locked': lead.leadNameLocked,
        'input_source': lead.inputSource.name,
        'location': lead.location,
        'gps_coordinates': lead.gpsCoordinates,
        'village': lead.village,
        'taluk': lead.taluk,
        'district': lead.district,
        'pincode': lead.pincode,
        'survey_number': lead.surveyNumber,
        'sub_division': lead.subDivision,
        'additional_survey_numbers':
            lead.additionalSurveyNumbers.map((s) => s.toJson()).toList(),
        'land_extent': lead.landExtent,
        'owner_name': lead.ownerName,
        'contact_details': lead.contactDetails,
        'contact_type': lead.contactType,
        'contact_relation': lead.contactRelation,
        'additional_owners':
            lead.additionalOwners.map((o) => o.toJson()).toList(),
        'broker_name': lead.brokerName,
        'broker_contact': lead.brokerContact,
        if (lead.brokerChain != null) 'broker_chain': lead.brokerChain,
        'additional_brokers':
            lead.additionalBrokers.map((o) => o.toJson()).toList(),
        'source_contact_name': lead.sourceContactName,
        'source_contact_number': lead.sourceContactNumber,
        'land_type': lead.landType.name,
        'land_type_other': lead.landTypeOther,
        'road_width': lead.roadWidth,
        'access_details': lead.accessDetails,
        'notes': lead.notes,
        'site_photo_url': lead.sitePhotoUrl,
        'site_photo_urls': lead.sitePhotoUrls,
        'added_on': lead.addedOn.toIso8601String(),
        'created_by_name': lead.createdByName,
        'created_by_role': lead.createdByRole,
        'status': lead.status.name,
        'drop_reason': lead.dropReason,
        'drop_notes': lead.dropNotes,
      };

  static LandLead _leadFromMap(Map<String, dynamic> m) {
    return LandLead(
      leadId: m['lead_id'] as String? ?? '',
      leadName: m['lead_name'] as String? ?? '',
      leadNameLocked: m['lead_name_locked'] as bool? ?? false,
      inputSource: InputSource.values.firstWhere(
        (e) => e.name == m['input_source'],
        orElse: () => InputSource.landowner,
      ),
      location: m['location'] as String? ?? '',
      gpsCoordinates: m['gps_coordinates'] as String? ?? '',
      village: m['village'] as String? ?? '',
      taluk: m['taluk'] as String? ?? '',
      district: m['district'] as String? ?? '',
      pincode: m['pincode'] as String? ?? '',
      surveyNumber: m['survey_number'] as String? ?? '',
      subDivision: m['sub_division'] as String? ?? '',
      additionalSurveyNumbers: (m['additional_survey_numbers'] as List?)
              ?.whereType<Map>()
              .map((e) => SurveyEntry.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      landExtent: m['land_extent'] as String? ?? '',
      ownerName: m['owner_name'] as String? ?? '',
      contactDetails: m['contact_details'] as String? ?? '',
      contactType: m['contact_type'] as String? ?? '',
      contactRelation: m['contact_relation'] as String? ?? '',
      additionalOwners: (m['additional_owners'] as List?)
              ?.whereType<Map>()
              .map((e) => OwnerContact.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      brokerName: m['broker_name'] as String? ?? '',
      brokerContact: m['broker_contact'] as String? ?? '',
      brokerChain: (m['broker_chain'] as num?)?.toInt(),
      additionalBrokers: (m['additional_brokers'] as List?)
              ?.whereType<Map>()
              .map((e) => OwnerContact.fromJson(Map<String, dynamic>.from(e)))
              .toList() ??
          const [],
      sourceContactName: m['source_contact_name'] as String? ?? '',
      sourceContactNumber: m['source_contact_number'] as String? ?? '',
      landType: LandType.values.firstWhere(
        (e) => e.name == m['land_type'],
        orElse: () => LandType.agricultural,
      ),
      landTypeOther: m['land_type_other'] as String? ?? '',
      roadWidth: m['road_width'] as String? ?? '',
      accessDetails: m['access_details'] as String? ?? '',
      notes: m['notes'] as String? ?? '',
      sitePhotoUrl: m['site_photo_url'] as String? ?? '',
      sitePhotoUrls: (m['site_photo_urls'] as List?)
              ?.map((e) => e.toString())
              .toList() ??
          const [],
      addedOn: DateTime.tryParse(m['added_on'] as String? ?? '') ??
          DateTime.now(),
      createdByName: m['created_by_name'] as String? ?? '',
      createdByRole: m['created_by_role'] as String? ?? '',
      status: parseLeadStatus(m['status'] as String?),
      dropReason: m['drop_reason'] as String? ?? '',
      dropNotes: m['drop_notes'] as String? ?? '',
    );
  }
}

