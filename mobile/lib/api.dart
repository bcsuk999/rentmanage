import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

import 'session_cache.dart';

/// Base URL of the rentmanage API.
///
/// Production (Render): https://rentmanage-backend.onrender.com
/// Local dev: `http://10.0.2.2:3000` on the Android emulator,
/// `http://localhost:3000` on iOS simulator/desktop, or
/// `http://LAN-IP:3000` on a physical phone.
const String apiBaseUrl = 'https://rentmanage-backend.onrender.com';

class ApiException implements Exception {
  ApiException(this.message, {this.errors = const [], this.statusCode});

  final String message;
  final List<dynamic> errors;

  /// HTTP status when the server answered, null on network failures.
  final int? statusCode;

  @override
  String toString() => message;
}

/// Unpaid rent carried over from cycles that have already ended.
class MemberOverdue {
  MemberOverdue({required this.period, required this.amount});

  /// Human label for the lapsed span, e.g. '12 Sep to 11 Oct'.
  final String period;
  final double amount;

  factory MemberOverdue.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return MemberOverdue(
      period: '${json['period']}',
      amount: asDouble(json['amt']),
    );
  }

  Map<String, dynamic> toJson() => {'period': period, 'amt': amount};
}

/// A member of a room, with their own details and the rent snapshot for the
/// cycle running today.
class RoomMember {
  RoomMember({
    required this.id,
    required this.name,
    required this.rent,
    required this.paid,
    required this.pending,
    required this.status,
    required this.mobile,
    this.aadhaarNumber = '',
    this.avatarUrl,
    this.monthlyRent = 0,
    this.rentStartDate,
    this.joiningDate,
    this.overdue,
    this.dueDate,
  });

  final String id;
  final String name;
  final double rent;
  final double paid;
  final double pending;
  final String status;

  final String mobile;
  final String aadhaarNumber;

  /// Short-lived signed URL for the member's photo, or null when they have none.
  final String? avatarUrl;
  final double monthlyRent;
  final DateTime? rentStartDate;
  final DateTime? joiningDate;

  /// Rent still unpaid from cycles that already ended, or null when there is
  /// none. Separate from [pending], which is only the running cycle.
  final MemberOverdue? overdue;

  /// End of the member's current rent cycle (null when the backend predates it).
  final DateTime? dueDate;

  /// 0..1 fraction of rent collected. Safe when rent is 0.
  double get progress => rent <= 0 ? 0 : (paid / rent).clamp(0.0, 1.0);

  /// Everything still owed: the running cycle plus any ended-cycle carry-over.
  double get totalDue => pending + (overdue?.amount ?? 0);

  factory RoomMember.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    final rawOverdue = json['overdue'];
    return RoomMember(
      id: '${json['id']}',
      name: '${json['name']}',
      rent: asDouble(json['rent']),
      paid: asDouble(json['paid']),
      pending: asDouble(json['pending']),
      status: '${json['status']}',
      mobile: '${json['mobile'] ?? ''}',
      aadhaarNumber: '${json['aadhaarNumber'] ?? ''}',
      avatarUrl: json['avatarUrl'] as String?,
      monthlyRent: asDouble(json['monthlyRent']),
      rentStartDate: json['rentStartDate'] == null
          ? null
          : DateTime.tryParse('${json['rentStartDate']}'),
      joiningDate: json['joiningDate'] == null
          ? null
          : DateTime.tryParse('${json['joiningDate']}'),
      overdue: rawOverdue is Map
          ? MemberOverdue.fromJson(rawOverdue.cast<String, dynamic>())
          : null,
      dueDate: json['dueDate'] == null
          ? null
          : DateTime.tryParse('${json['dueDate']}'),
    );
  }

  Map<String, dynamic> toJson() => {
    'id': id,
    'name': name,
    'rent': rent,
    'paid': paid,
    'pending': pending,
    'status': status,
    'mobile': mobile,
    'aadhaarNumber': aadhaarNumber,
    if (avatarUrl != null) 'avatarUrl': avatarUrl,
    'monthlyRent': monthlyRent,
    if (rentStartDate != null)
      'rentStartDate': rentStartDate!.toIso8601String(),
    if (joiningDate != null) 'joiningDate': joiningDate!.toIso8601String(),
    if (overdue != null) 'overdue': overdue!.toJson(),
    if (dueDate != null) 'dueDate': dueDate!.toIso8601String(),
  };
}

class Room {
  Room({
    required this.id,
    required this.roomNumber,
    required this.status,
    required this.capacity,
    required this.memberCount,
    required this.isFull,
    required this.paymentState,
    required this.totalPending,
    required this.totalRent,
    required this.totalPaid,
    required this.members,
    this.notes,
  });

  final String id;
  final String roomNumber;
  final String status;
  final int capacity;
  final int memberCount;
  final bool isFull;
  final String paymentState;
  final double totalPending;
  final double totalRent;
  final double totalPaid;
  final List<RoomMember> members;
  final String? notes;

  factory Room.fromJson(Map<String, dynamic> json) {
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    final rawMembers = (json['members'] as List? ?? []);
    return Room(
      id: '${json['_id']}',
      roomNumber: '${json['roomNumber']}',
      status: '${json['status']}',
      capacity: asInt(json['capacity']),
      memberCount: asInt(json['memberCount']),
      isFull: json['isFull'] == true,
      paymentState: '${json['paymentState']}',
      totalPending: asDouble(json['totalPending']),
      totalRent: asDouble(json['totalRent']),
      totalPaid: asDouble(json['totalPaid']),
      notes: json['notes'] == null ? null : '${json['notes']}',
      members: rawMembers
          .map((e) => RoomMember.fromJson((e as Map).cast<String, dynamic>()))
          .toList(),
    );
  }

  Map<String, dynamic> toJson() => {
    '_id': id,
    'roomNumber': roomNumber,
    'status': status,
    'capacity': capacity,
    'memberCount': memberCount,
    'isFull': isFull,
    'paymentState': paymentState,
    'totalPending': totalPending,
    'totalRent': totalRent,
    'totalPaid': totalPaid,
    'notes': notes,
    'members': members.map((m) => m.toJson()).toList(),
  };
}

/// One row of the room details screen: member + their period for the range.
class RoomDetailRow {
  RoomDetailRow({
    required this.memberId,
    required this.name,
    required this.mobile,
    required this.monthlyRent,
    required this.rent,
    required this.paid,
    required this.pending,
    required this.status,
    this.avatarUrl,
    this.overdue = 0,
    this.periodId,
    this.periodStart,
    this.periodEnd,
  });

  final String memberId;
  final String name;
  final String mobile;
  final double monthlyRent;
  final double rent;
  final double paid;
  final double pending;
  final String status;

  /// Short-lived signed URL for the member's photo, or null when they have none.
  final String? avatarUrl;

  /// Unpaid rent carried over from cycles that have already ended.
  final double overdue;
  final String? periodId;
  final DateTime? periodStart;
  final DateTime? periodEnd;

  /// Everything this member owes right now: this cycle plus carry-over.
  double get totalDue => pending + overdue;

  double get progress => rent <= 0 ? 0 : (paid / rent).clamp(0.0, 1.0);

  factory RoomDetailRow.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    DateTime? asDate(dynamic v) => v == null ? null : DateTime.tryParse('$v');
    final member = (json['member'] as Map? ?? {}).cast<String, dynamic>();
    final period = (json['period'] as Map?)?.cast<String, dynamic>();
    final overdue = (json['overdue'] as Map?)?.cast<String, dynamic>();
    return RoomDetailRow(
      memberId: '${member['_id']}',
      name: '${member['name']}',
      mobile: '${member['mobile'] ?? '-'}',
      monthlyRent: asDouble(member['monthlyRent']),
      rent: period == null ? 0 : asDouble(period['rentAmount']),
      paid: period == null ? 0 : asDouble(period['paidAmount']),
      pending: period == null ? 0 : asDouble(period['pendingAmount']),
      overdue: overdue == null ? 0 : asDouble(overdue['amt']),
      status: '${json['status'] ?? 'No period'}',
      avatarUrl: member['avatarUrl'] as String?,
      periodId: period == null ? null : '${period['_id']}',
      periodStart: period == null ? null : asDate(period['startDate']),
      periodEnd: period == null ? null : asDate(period['endDate']),
    );
  }
}

class RoomDetail {
  RoomDetail({
    required this.room,
    required this.rows,
    required this.totalRent,
    required this.totalPaid,
    required this.totalPending,
    required this.totalOverdue,
    required this.totalDue,
    required this.paymentState,
    required this.capacity,
    required this.isFull,
    required this.memberCount,
  });

  final Room room;
  final List<RoomDetailRow> rows;
  final double totalRent;
  final double totalPaid;
  final double totalPending;

  /// Carry-over from cycles that have already ended. Included in [totalDue]
  /// on current servers — never add it again.
  final double totalOverdue;

  /// The room's full balance exactly as reported by the server. Older servers
  /// omit it, in which case the factories below derive it from pending + overdue.
  final double totalDue;

  final String paymentState;
  final int capacity;
  final bool isFull;
  final int memberCount;

  /// Build a detail straight from the rooms-list response.
  ///
  /// `/api/landlord/rooms` already carries the current-cycle figures and the
  /// overdue carry-over for every member — only the period ids/dates and the
  /// server summary are exclusive to the individual room endpoint. Those are
  /// filled in by the background `roomDetail()` refresh; until then the page
  /// can render from this snapshot without another rooms-list request.
  factory RoomDetail.fromRoom(Room room) {
    final rows = room.members
        .map(
          (m) => RoomDetailRow(
            memberId: m.id,
            name: m.name,
            mobile: m.mobile,
            monthlyRent: m.monthlyRent,
            rent: m.rent,
            paid: m.paid,
            pending: m.pending,
            status: m.status,
            overdue: m.overdue?.amount ?? 0,
            avatarUrl: m.avatarUrl,
            // Only the individual room response has period ids/dates.
            periodId: null,
            periodStart: null,
            periodEnd: null,
          ),
        )
        .toList();
    // The rooms list reports the current cycle and the carry-over separately,
    // so its total due is their sum. The individual endpoint sends totalDue
    // already, and that value is used verbatim once it arrives.
    final totalOverdue = rows.fold<double>(0, (sum, row) => sum + row.overdue);
    return RoomDetail(
      room: room,
      rows: rows,
      totalRent: room.totalRent,
      totalPaid: room.totalPaid,
      totalPending: room.totalPending,
      totalOverdue: totalOverdue,
      totalDue: room.totalPending + totalOverdue,
      paymentState: room.paymentState,
      capacity: room.capacity,
      isFull: room.isFull,
      memberCount: room.memberCount,
    );
  }

  factory RoomDetail.fromJson(Map<String, dynamic> json, Room room) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    final summary = (json['summary'] as Map? ?? {}).cast<String, dynamic>();
    final rows = ((json['members'] as List? ?? []).cast<Map>())
        .map((e) => RoomDetailRow.fromJson(e.cast<String, dynamic>()))
        .toList();
    // Older servers omit totalOverdue; derive it from the rows so older builds
    // still report the carry-over.
    final totalOverdue = summary['totalOverdue'] != null
        ? asDouble(summary['totalOverdue'])
        : rows.fold<double>(0, (sum, row) => sum + row.overdue);
    // totalPending already includes the overdue cycles on current servers, so
    // use the server's totalDue verbatim instead of adding totalOverdue again.
    final totalPending = asDouble(summary['totalPending']);
    final totalDue = summary['totalDue'] != null
        ? asDouble(summary['totalDue'])
        : totalPending + totalOverdue;
    return RoomDetail(
      room: room,
      rows: rows,
      totalRent: asDouble(summary['totalRent']),
      totalPaid: asDouble(summary['totalPaid']),
      totalPending: totalPending,
      totalOverdue: totalOverdue,
      totalDue: totalDue,
      paymentState: '${summary['paymentState'] ?? ''}',
      capacity: asInt(json['capacity']),
      isFull: json['isFull'] == true,
      memberCount: asInt(summary['memberCount']),
    );
  }
}

class ApiClient {
  ApiClient(this.baseUrl);

  final String baseUrl;
  String? token;

  /// Fired once per 401 answer (expired/revoked token) so every screen
  /// returns to sign-in instead of error-looping. Set by the app shell.
  /// Never throws: _throw still raises the ApiException for local handling.
  /// Carries the reason - the server's own message when it refused the token
  /// (for example a sign-in on another device) - so the sign-out toast can
  /// explain what happened instead of always saying "session expired".
  void Function(String message)? onAuthExpired;

  /// Called when a request cannot reach the server, or when a response proves
  /// that the server is reachable again.
  void Function()? onConnectionLost;
  void Function()? onConnectionRestored;

  Map<String, String> get _headers => {
    'Content-Type': 'application/json',
    if (token != null) 'Authorization': 'Bearer $token',
  };

  /// Every request fails fast after this long. Without it a cold backend
  /// (Render spins down when idle) leaves the UI stuck on skeletons with the
  /// buttons disabled for a minute or more - which reads as a frozen app.
  static const Duration _requestTimeout = Duration(seconds: 25);

  /// Runs one HTTP call with a timeout, surfacing hangs and network failures as
  /// a normal [ApiException].
  Future<http.Response> _send(
    Future<http.Response> Function() run, {
    bool skipAuthCheck = false,
    bool markConnectionRestored = true,
  }) async {
    if (!skipAuthCheck && token != null && SessionCache.isTokenExpired(token)) {
      try {
        onAuthExpired?.call('Session expired. Please sign in again.');
      } catch (_) {}
      throw ApiException('Session expired. Sign in again.', statusCode: 401);
    }
    try {
      final response = await run().timeout(_requestTimeout);
      if (markConnectionRestored) onConnectionRestored?.call();
      return response;
    } on TimeoutException {
      onConnectionLost?.call();
      throw ApiException(
        'The server is taking too long to respond. Check your connection and try again.',
      );
    } on http.ClientException {
      onConnectionLost?.call();
      throw ApiException(
        'Could not reach the server. Check your connection and try again.',
      );
    }
  }

  /// Checks connectivity using the API's existing root route, without auth.
  /// Closing the client on timeout prevents abandoned probes accumulating.
  Future<void> checkConnection() async {
    final client = http.Client();
    try {
      final response = await client
          .get(Uri.parse('$baseUrl/'))
          .timeout(const Duration(milliseconds: 900));
      if (response.statusCode < 200 || response.statusCode >= 300) {
        throw ApiException(
          'Connection check failed (${response.statusCode}).',
          statusCode: response.statusCode,
        );
      }
      onConnectionRestored?.call();
    } on TimeoutException {
      onConnectionLost?.call();
      throw ApiException('Connection check timed out.');
    } on http.ClientException {
      onConnectionLost?.call();
      throw ApiException('Could not reach the server.');
    } finally {
      client.close();
    }
  }

  Future<http.Response> _get(Uri uri) =>
      _send(() => http.get(uri, headers: _headers));

  Future<http.Response> _post(Uri uri, {Object? body}) =>
      _send(() => http.post(uri, headers: _headers, body: body));

  Future<http.Response> _patch(Uri uri, {Object? body}) =>
      _send(() => http.patch(uri, headers: _headers, body: body));

  Never _throw(http.Response res) {
    String message = 'Request failed (${res.statusCode}).';
    try {
      final body = jsonDecode(res.body);
      if (body is Map && body['error'] is String) {
        message = body['error'] as String;
      }
    } catch (_) {
      // Keep the default message when the body is not JSON.
    }
    if (res.statusCode == 401) {
      try {
        // The server's own wording carries the reason, e.g. "Account logged in
        // somewhere else. Please login again." for a sign-in on another device.
        onAuthExpired?.call(message);
      } catch (_) {
        // Sign-out routing must never break error reporting.
      }
    }
    throw ApiException(message, statusCode: res.statusCode);
  }

  /// Returns the signed-in landlord map and stores the token.
  /// [mobile] is the 10-digit landlord mobile number.
  Future<Map<String, dynamic>> login(String mobile, String password) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/auth/login'),
      body: jsonEncode({'mobile': mobile, 'password': password}),
    );
    if (res.statusCode != 200) _throw(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    token = body['token'] as String?;
    return (body['user'] as Map).cast<String, dynamic>();
  }

  /// Registers a landlord with mobile + password. Returns the new user map
  /// and stores the token, same shape as [login].
  Future<Map<String, dynamic>> register({
    required String mobile,
    required String password,
    String? name,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/auth/register'),
      body: jsonEncode({
        'mobile': mobile,
        'password': password,
        if (name != null && name.trim().isNotEmpty) 'name': name.trim(),
      }),
    );
    if (res.statusCode != 201) _throw(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    token = body['token'] as String?;
    return (body['user'] as Map).cast<String, dynamic>();
  }

  /// Every room with its members, on the rent cycle running today. [status] is a
  /// room status (Occupied/Empty/Maintenance), [paymentState] is
  /// Every room, unfiltered, on the rent cycle running today. Finding a room or
  /// member by name or number is [search]'s job, and historical figures come
  /// from [landlordSummary]. The list is cached on-device for offline-first
  /// startup.
  Future<List<Room>> rooms() async {
    final uri = Uri.parse('$baseUrl/api/landlord/rooms');
    final res = await _get(uri);
    if (res.statusCode != 200) _throw(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (body['rooms'] as List? ?? []);
    final rooms = list
        .map((e) => Room.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    // Best-effort cache; never fail the request because of storage.
    try {
      await SessionCache.saveRooms(rooms);
    } catch (_) {
      // ignore cache write failures
    }
    return rooms;
  }

  /// Portfolio totals. Pass [from]/[to] ('YYYY-MM-DD') for one closed period;
  /// both or neither. With neither the server reports a running total up to
  /// today, which is what the dashboard tiles show.
  Future<LandlordSummary> landlordSummary({String? from, String? to}) async {
    final params = <String, String>{};
    if (from != null && from.isNotEmpty) params['from'] = from;
    if (to != null && to.isNotEmpty) params['to'] = to;
    final uri = Uri.parse(
      '$baseUrl/api/landlord/summary',
    ).replace(queryParameters: params.isEmpty ? null : params);
    final res = await _get(uri);
    if (res.statusCode != 200) _throw(res);
    return LandlordSummary.fromJson(
      jsonDecode(res.body) as Map<String, dynamic>,
    );
  }

  /// Find rooms and members by one term, with no period: every hit carries
  /// whatever is current today. Matches room number (prefix), room notes, and
  /// member name / mobile / aadhaar. Rooms come first in the list, then members.
  /// [limit] caps each kind and sets [SearchResults.truncated] when hits drop.
  Future<SearchResults> search(String term, {int? limit}) async {
    final q = term.trim();
    final params = <String, String>{'search': q};
    if (limit != null) params['limit'] = '$limit';
    final uri = Uri.parse(
      '$baseUrl/api/landlord/search',
    ).replace(queryParameters: params);
    final res = await _get(uri);
    if (res.statusCode != 200) _throw(res);
    return SearchResults.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Full room details for the rent cycle running today.
  Future<RoomDetail> roomDetail(String id) async {
    final uri = Uri.parse('$baseUrl/api/landlord/room/$id');
    final detailRes = await _get(uri);
    if (detailRes.statusCode != 200) _throw(detailRes);
    final body = jsonDecode(detailRes.body) as Map<String, dynamic>;
    final roomJson = (body['room'] as Map).cast<String, dynamic>();
    // Reuse the list endpoint shape for the header card by merging totals.
    final room = Room(
      id: id,
      roomNumber: '${roomJson['roomNumber']}',
      status: '${roomJson['status']}',
      capacity: 0,
      memberCount: 0,
      isFull: false,
      paymentState: '',
      totalPending: 0,
      totalRent: 0,
      totalPaid: 0,
      members: const [],
    );
    return RoomDetail.fromJson(body, room);
  }

  /// Create a room (admin only).
  Future<Map<String, dynamic>> createRoom({
    required String roomNumber,
    required int capacity,
    required String status,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/rooms'),
      body: jsonEncode({
        'roomNumber': roomNumber,
        'capacity': capacity,
        'status': status,
      }),
    );
    if (res.statusCode != 201) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Update a room (admin only).
  Future<Map<String, dynamic>> updateRoom({
    required String roomId,
    required String roomNumber,
    required int capacity,
    required String status,
    String? notes,
  }) async {
    final res = await _patch(
      Uri.parse('$baseUrl/api/rooms/$roomId'),
      body: jsonEncode({
        'roomNumber': roomNumber,
        'capacity': capacity,
        'status': status,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      }),
    );
    if (res.statusCode != 200) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Add a member to a room (admin only). Throws [ApiException] when full.
  Future<Map<String, dynamic>> addMember(
    String roomId,
    Map<String, dynamic> data,
  ) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/rooms/$roomId/members'),
      body: jsonEncode(data),
    );
    if (res.statusCode != 201) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Update a member (name, mobile, rent, aadhaar, dates, notes).
  Future<Map<String, dynamic>> updateMember(
    String memberId,
    Map<String, dynamic> data,
  ) async {
    final res = await _patch(
      Uri.parse('$baseUrl/api/members/$memberId'),
      body: jsonEncode(data),
    );
    if (res.statusCode != 200) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Upload member image (avatar, aadhaar-front, aadhaar-back).
  ///
  /// Bytes instead of a path so the same call works on native and web, where
  /// the picker returns a `blob:` URL rather than a file.
  Future<Map<String, dynamic>> uploadMemberImage({
    required String memberId,
    required String kind, // avatar | aadhaar-front | aadhaar-back
    required Uint8List bytes,
    String filename = 'image.webp',
  }) async {
    final uri = Uri.parse('$baseUrl/api/members/$memberId/images/$kind');
    final req = http.MultipartRequest('POST', uri);
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    req.files.add(
      http.MultipartFile.fromBytes('image', bytes, filename: filename),
    );
    final streamed = await req.send().timeout(_requestTimeout);
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode != 200) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  Future<Map<String, dynamic>> deleteMemberImage({
    required String memberId,
    required String kind,
  }) async {
    final res = await _send(
      () => http.delete(
        Uri.parse('$baseUrl/api/members/$memberId/images/$kind'),
        headers: _headers,
      ),
    );
    if (res.statusCode != 200) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Upload an image before the member exists. The returned `upload.id` is
  /// passed to [addMember] as `stagedImages` and linked server-side.
  Future<Map<String, dynamic>> uploadStagedMemberImage({
    required String kind,
    required Uint8List bytes,
    String filename = 'image.webp',
  }) async {
    final uri = Uri.parse('$baseUrl/api/members/images/staged/$kind');
    final req = http.MultipartRequest('POST', uri);
    if (token != null) req.headers['Authorization'] = 'Bearer $token';
    req.files.add(
      http.MultipartFile.fromBytes('image', bytes, filename: filename),
    );
    final streamed = await req.send().timeout(_requestTimeout);
    final res = await http.Response.fromStream(streamed);
    if (res.statusCode != 201) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Best-effort cleanup for a staged image the user removed or replaced.
  Future<void> deleteStagedMemberImage(String uploadId) async {
    final res = await _send(
      () => http.delete(
        Uri.parse('$baseUrl/api/members/images/staged/$uploadId'),
        headers: _headers,
      ),
    );
    if (res.statusCode != 200) _throw(res);
  }

  /// Vacate a member on [vacatingDate] (YYYY-MM-DD), keeping their history.
  Future<Map<String, dynamic>> vacateMember(
    String memberId, {
    required String vacatingDate,
    String? notes,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/members/$memberId/vacate'),
      body: jsonEncode({
        'vacatingDate': vacatingDate,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      }),
    );
    if (res.statusCode != 200) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Write off unpaid rent for a vacated member, oldest cycle first.
  Future<Map<String, dynamic>> waiveMemberDebt(
    String memberId, {
    required String amount,
    String? notes,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/members/$memberId/waive'),
      body: jsonEncode({
        'amount': amount,
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      }),
    );
    if (res.statusCode != 200) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Former tenants with billed, collected, waived and outstanding totals.
  Future<VacatedMembersReport> vacatedMembers() async {
    final res = await _get(Uri.parse('$baseUrl/api/members/vacated'));
    if (res.statusCode != 200) _throw(res);
    return VacatedMembersReport.fromJson(
      jsonDecode(res.body) as Map<String, dynamic>,
    );
  }

  /// Record a payment against a rent period (admin only).
  Future<Map<String, dynamic>> recordPayment({
    required String rentPeriodId,
    required String amount,
    required String paymentDate,
    required String paymentMethod,
    String? reference,
    String? notes,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/payments'),
      body: jsonEncode({
        'rentPeriodId': rentPeriodId,
        'amount': amount,
        'paymentDate': paymentDate,
        'paymentMethod': paymentMethod,
        if (reference != null && reference.trim().isNotEmpty)
          'reference': reference.trim(),
        if (notes != null && notes.trim().isNotEmpty) 'notes': notes.trim(),
      }),
    );
    if (res.statusCode != 201) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Edit a saved payment's amount and/or note. The server re-splits the
  /// amount across the member's cycles and recalculates every touched total.
  Future<Map<String, dynamic>> updatePayment({
    required String paymentId,
    String? amount,
    String? notes,
  }) async {
    final res = await _patch(
      Uri.parse('$baseUrl/api/payments/$paymentId'),
      body: jsonEncode({'amount': ?amount, 'notes': ?notes}),
    );
    if (res.statusCode != 200) _throw(res);
    return (jsonDecode(res.body) as Map).cast<String, dynamic>();
  }

  /// Permanently delete a payment recorded by mistake. The server restores
  /// the rent totals of every cycle the payment had credited.
  Future<void> deletePayment(String paymentId) async {
    final res = await _send(
      () => http.delete(
        Uri.parse('$baseUrl/api/payments/$paymentId'),
        headers: _headers,
      ),
    );
    if (res.statusCode != 200) _throw(res);
  }

  /// Members holding overdue rent, with each overdue period.
  Future<OverdueReport> overdue() async {
    final res = await _get(Uri.parse('$baseUrl/api/overdue'));
    if (res.statusCode != 200) _throw(res);
    return OverdueReport.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Paged payment history. Filters mirror the backend query params.
  Future<PaymentsPage> payments({
    String? roomId,
    String? memberId,
    String? paymentMethod,
    String? from,
    String? to,
    int page = 1,
  }) async {
    final params = <String, String>{'page': '$page'};
    if (roomId != null && roomId.isNotEmpty) params['roomId'] = roomId;
    if (memberId != null && memberId.isNotEmpty) params['memberId'] = memberId;
    if (paymentMethod != null && paymentMethod.isNotEmpty) {
      params['paymentMethod'] = paymentMethod;
    }
    if (from != null && from.isNotEmpty) params['from'] = from;
    if (to != null && to.isNotEmpty) params['to'] = to;
    final uri = Uri.parse(
      '$baseUrl/api/payments',
    ).replace(queryParameters: params);
    final res = await _get(uri);
    if (res.statusCode != 200) _throw(res);
    return PaymentsPage.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Paged expense records. Filters mirror the backend query params.
  Future<ExpensesPage> expenses({
    String? expenseType,
    String? q,
    String? from,
    String? to,
    int page = 1,
  }) async {
    final params = <String, String>{'page': '$page'};
    if (expenseType != null && expenseType.isNotEmpty) {
      params['expenseType'] = expenseType;
    }
    if (q != null && q.isNotEmpty) params['q'] = q;
    if (from != null && from.isNotEmpty) params['from'] = from;
    if (to != null && to.isNotEmpty) params['to'] = to;
    final uri = Uri.parse(
      '$baseUrl/api/landlord/expenses',
    ).replace(queryParameters: params);
    final res = await _get(uri);
    if (res.statusCode != 200) _throw(res);
    return ExpensesPage.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Record one expense: type, remark and amount.
  Future<ExpenseRecord> recordExpense({
    required String expenseType,
    required String remark,
    required String amount,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/landlord/expenses'),
      body: jsonEncode({
        'expenseType': expenseType,
        'remark': remark.trim(),
        'amount': amount,
      }),
    );
    if (res.statusCode != 201) _throw(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    return ExpenseRecord.fromJson(
      (body['expense'] as Map).cast<String, dynamic>(),
    );
  }

  /// A member's rent periods (for choosing which obligation is being paid).
  Future<List<MemberPeriod>> memberPeriods(String memberId) async {
    final res = await _get(Uri.parse('$baseUrl/api/landlord/member/$memberId'));
    if (res.statusCode != 200) _throw(res);
    final body = jsonDecode(res.body) as Map<String, dynamic>;
    final list = (body['periods'] as List? ?? []);
    return list
        .map((e) => MemberPeriod.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
  }

  /// Full member profile (info + periods + totals) for the Member Details page.
  Future<MemberProfile> memberProfile(String memberId) async {
    final res = await _get(Uri.parse('$baseUrl/api/landlord/member/$memberId'));
    if (res.statusCode != 200) _throw(res);
    return MemberProfile.fromJson(jsonDecode(res.body) as Map<String, dynamic>);
  }

  /// Change the signed-in account password.
  Future<void> changePassword({
    required String currentPassword,
    required String newPassword,
    required String confirmPassword,
  }) async {
    final res = await _post(
      Uri.parse('$baseUrl/api/auth/change-password'),
      body: jsonEncode({
        'currentPassword': currentPassword,
        'newPassword': newPassword,
        'confirmPassword': confirmPassword,
      }),
    );
    if (res.statusCode != 200) _throw(res);
  }
}

/// Payment methods accepted by the API.
const List<String> paymentMethods = ['Cash', 'UPI', 'Bank Transfer', 'Other'];

/// Expense types accepted by the API.
const List<String> expenseTypes = ['Electricity', 'Water', 'Damages', 'Other'];

/// One overdue rent period of a member.
class OverduePeriod {
  OverduePeriod({
    required this.id,
    required this.start,
    required this.end,
    required this.rent,
    required this.paid,
    required this.pending,
  });

  final String id;
  final DateTime? start;
  final DateTime? end;
  final double rent;
  final double paid;
  final double pending;

  factory OverduePeriod.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return OverduePeriod(
      id: '${json['id']}',
      start: json['startDate'] == null
          ? null
          : DateTime.tryParse('${json['startDate']}'),
      end: json['endDate'] == null
          ? null
          : DateTime.tryParse('${json['endDate']}'),
      rent: asDouble(json['rentAmount']),
      paid: asDouble(json['paidAmount']),
      pending: asDouble(json['pendingAmount']),
    );
  }
}

/// A member holding overdue rent, with each overdue period.
class OverdueMember {
  OverdueMember({
    required this.memberId,
    required this.name,
    required this.mobile,
    required this.roomNumber,
    required this.periodCount,
    required this.totalOverdue,
    required this.periods,
    this.currentPending = 0,
    this.roomId = '',
    this.avatarUrl,
    this.dueDate,
  });

  final String memberId;
  final String name;
  final String mobile;
  final String roomNumber;

  /// Short-lived signed URL for the member's photo, or null when they have
  /// none. The card falls back to the soft initial avatar.
  final String? avatarUrl;

  /// Id of the room the member lives in, when known. Lets the overdue card
  /// open the member page (to fix a missing phone number, for example).
  final String roomId;
  final int periodCount;
  final double totalOverdue;
  final List<OverduePeriod> periods;

  /// Rent still owed on the cycle running today, from the rooms-list row.
  /// Together with [totalOverdue] this is the member's full balance.
  final double currentPending;

  /// End of the member's current rent cycle, when the snapshot carries it.
  /// Used to build a reminder without re-fetching the member profile.
  final DateTime? dueDate;

  factory OverdueMember.fromJson(Map<String, dynamic> json) {
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    final rows = (json['periods'] as List? ?? []);
    final room = json['roomId'];
    return OverdueMember(
      memberId: '${json['memberId']}',
      name: '${json['name']}',
      mobile: '${json['mobile'] ?? ''}',
      roomNumber: '${json['roomNumber'] ?? '-'}',
      roomId: room is Map ? '${room['_id'] ?? ''}' : '${room ?? ''}',
      periodCount: asInt(json['periodCount']),
      totalOverdue: asDouble(json['totalOverdue']),
      periods: rows
          .map(
            (e) => OverduePeriod.fromJson((e as Map).cast<String, dynamic>()),
          )
          .toList(),
      currentPending: asDouble(json['currentPending']),
      avatarUrl: json['avatarUrl'] as String?,
      dueDate: json['dueDate'] == null
          ? null
          : DateTime.tryParse('${json['dueDate']}'),
    );
  }
}

class OverdueReport {
  OverdueReport({
    required this.members,
    required this.memberCount,
    required this.totalOverdue,
  });

  final List<OverdueMember> members;
  final int memberCount;
  final double totalOverdue;

  factory OverdueReport.fromJson(Map<String, dynamic> json) {
    final summary = (json['summary'] as Map? ?? {}).cast<String, dynamic>();
    final rows = (json['members'] as List? ?? []);
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    return OverdueReport(
      members: rows
          .map(
            (e) => OverdueMember.fromJson((e as Map).cast<String, dynamic>()),
          )
          .toList(),
      memberCount: asInt(summary['memberCount']),
      totalOverdue: asDouble(summary['totalOverdue']),
    );
  }

  /// Builds an overdue report from the already-fetched room list, reusing the
  /// per-member `overdue` snapshot so the overdue tab does not need a separate
  /// `/api/overdue` call. A member is included only when they carry an overdue
  /// balance (`member.overdue != null`).
  ///
  /// The `overdue.period` label (e.g. `'11 Aug to 10 Nov'`) is parsed and split
  /// into one month per row using the member's `monthlyRent`, so a 300 overdue
  /// with 100 monthly rent shows three rows: 11 Aug–10 Sep, 11 Sep–10 Oct,
  /// 11 Oct–10 Nov. Overdue days are then calculated from these real period
  /// dates instead of being blank.
  factory OverdueReport.fromRooms(List<Room> rooms) {
    final rows = <OverdueMember>[];
    for (final room in rooms) {
      for (final m in room.members) {
        final o = m.overdue;
        if (o == null) continue;

        final periodLabel = o.period.trim();
        final toIdx = periodLabel.indexOf(' to ');
        if (toIdx <= 0) continue;

        final startStr = periodLabel.substring(0, toIdx).trim();
        final endStr = periodLabel.substring(toIdx + 4).trim();

        // Year context: prefer the member's rent start year, else current year.
        int year = DateTime.now().year;
        if (m.rentStartDate != null) year = m.rentStartDate!.year;

        final periodStart = _parseDayMonth(startStr, year);
        final periodEnd = _parseDayMonth(endStr, year);
        if (periodStart == null || periodEnd == null) continue;

        // If the labelled end falls before the start in the same year it wraps
        // into the next year (e.g. '25 Nov to 10 Jan').
        final actualEnd = periodEnd.isBefore(periodStart)
            ? DateTime.utc(year + 1, periodEnd.month, periodEnd.day)
            : periodEnd;

        final monthlyRent = m.monthlyRent;
        final totalOverdue = o.amount;

        // How many monthly rent cycles the overdue amount covers.
        int months = 1;
        if (monthlyRent > 0) {
          months = (totalOverdue / monthlyRent).round();
          if (months < 1) months = 1;
        }

        final periods = <OverduePeriod>[];
        double remaining = totalOverdue;
        for (int i = 0; i < months; i++) {
          // Dart's DateTime handles month overflow (e.g. month 13 → next Jan).
          final monthStart = DateTime.utc(
            periodStart.year,
            periodStart.month + i,
            periodStart.day,
          );
          final monthEnd = DateTime.utc(
            periodStart.year,
            periodStart.month + i + 1,
            periodStart.day - 1,
          );

          // Clamp the last month to the labelled overall end so we never render
          // past the period shown on the backend.
          final isLast = i == months - 1;
          final effectiveEnd = isLast && monthEnd.isAfter(actualEnd)
              ? actualEnd
              : monthEnd;

          double thisMonthAmt = monthlyRent;
          if (isLast) thisMonthAmt = remaining; // remainder lands on last month
          remaining -= thisMonthAmt;

          // Whatever of the month's rent is not still pending counts as paid.
          // The rooms snapshot only carries the overdue total, so for a fully
          // unpaid month this is 0 and for a partially paid one it is the
          // difference (e.g. ₹5,000 rent with ₹500 overdue → ₹4,500 paid).
          final thisMonthPaid = thisMonthAmt < monthlyRent
              ? monthlyRent - thisMonthAmt
              : 0.0;

          periods.add(
            OverduePeriod(
              id: '${m.id}-$i',
              start: monthStart,
              end: effectiveEnd,
              rent: monthlyRent,
              paid: thisMonthPaid,
              pending: thisMonthAmt,
            ),
          );
        }

        rows.add(
          OverdueMember(
            memberId: m.id,
            name: m.name,
            mobile: m.mobile,
            roomNumber: room.roomNumber,
            roomId: room.id,
            periodCount: periods.length,
            totalOverdue: totalOverdue,
            periods: periods,
            currentPending: m.pending,
            avatarUrl: m.avatarUrl,
            dueDate: m.dueDate,
          ),
        );
      }
    }
    rows.sort((a, b) => b.totalOverdue.compareTo(a.totalOverdue));
    return OverdueReport(
      members: rows,
      memberCount: rows.length,
      totalOverdue: rows.fold<double>(0, (s, r) => s + r.totalOverdue),
    );
  }

  /// Parses `'11 Aug'` style strings into a UTC date using [year].
  static DateTime? _parseDayMonth(String s, int year) {
    final parts = s.split(' ');
    if (parts.length < 2) return null;
    final day = int.tryParse(parts[0]);
    final month = _monthMap[parts[1].toLowerCase()];
    if (day == null || month == null) return null;
    return DateTime.utc(year, month, day);
  }

  static const Map<String, int> _monthMap = {
    'jan': 1,
    'feb': 2,
    'mar': 3,
    'apr': 4,
    'may': 5,
    'jun': 6,
    'jul': 7,
    'aug': 8,
    'sep': 9,
    'oct': 10,
    'nov': 11,
    'dec': 12,
  };
}

/// One search hit. Rooms and members arrive in the same list, so [type] is
/// what tells them apart; [matchedOn] names the field that matched.
sealed class SearchHit {
  const SearchHit({required this.matchedOn});

  /// 'roomNumber', 'notes', 'name', 'mobile' or 'aadhaarNumber'.
  final String matchedOn;
}

/// A room whose number or notes matched.
class SearchRoomHit extends SearchHit {
  const SearchRoomHit({
    required super.matchedOn,
    required this.id,
    required this.roomNumber,
    required this.status,
    required this.capacity,
    required this.memberCount,
    required this.members,
    this.notes,
  });

  final String id;
  final String roomNumber;
  final String status;
  final int capacity;
  final String? notes;
  final int memberCount;

  /// Just enough to recognise who is in there; a room hit carries no rent
  /// figures, so open the room for those.
  final List<SearchRoomMember> members;

  factory SearchRoomHit.fromJson(Map<String, dynamic> json) {
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    final members = (json['members'] as List? ?? [])
        .map(
          (e) => SearchRoomMember.fromJson((e as Map).cast<String, dynamic>()),
        )
        .toList();
    return SearchRoomHit(
      matchedOn: '${json['matchedOn'] ?? ''}',
      id: '${json['_id']}',
      roomNumber: '${json['roomNumber']}',
      status: '${json['status']}',
      capacity: asInt(json['capacity']),
      memberCount: asInt(json['memberCount']),
      notes: json['notes'] == null ? null : '${json['notes']}',
      members: members,
    );
  }
}

/// Who lives in a room hit.
class SearchRoomMember {
  SearchRoomMember({
    required this.id,
    required this.name,
    required this.mobile,
    required this.status,
    this.joiningDate,
  });

  final String id;
  final String name;
  final String mobile;
  final DateTime? joiningDate;

  /// 'active' or 'inactive'.
  final String status;

  factory SearchRoomMember.fromJson(Map<String, dynamic> json) =>
      SearchRoomMember(
        id: '${json['id']}',
        name: '${json['name']}',
        mobile: '${json['mobile'] ?? ''}',
        status: '${json['status'] ?? 'active'}',
        joiningDate: json['joiningDate'] == null
            ? null
            : DateTime.tryParse('${json['joiningDate']}'),
      );
}

/// A member whose name, mobile or aadhaar matched.
class SearchMemberHit extends SearchHit {
  const SearchMemberHit({
    required super.matchedOn,
    required this.id,
    required this.name,
    required this.mobile,
    required this.aadhaarNumber,
    required this.monthlyRent,
    required this.status,
    this.roomId,
    this.roomNumber,
    this.roomStatus,
    this.rent = 0,
    this.paid = 0,
    this.pending = 0,
    this.cycleStatus = 'No period',
    this.dueDate,
    this.vacatingDate,
    this.overdue,
    this.joiningDate,
  });

  final String id;
  final String name;
  final String mobile;
  final String aadhaarNumber;
  final double monthlyRent;

  /// 'active' or 'inactive'. Vacated members are still searchable.
  final String status;

  /// Null only if the member's room was deleted out from under them.
  final String? roomId;
  final String? roomNumber;
  final String? roomStatus;

  /// Rent snapshot for the cycle running today. A vacated member has none, so
  /// these stay 0 and [cycleStatus] reads 'No period'.
  final double rent;
  final double paid;
  final double pending;
  final String cycleStatus;
  final DateTime? dueDate;

  /// When they vacated, so the caller can label an inactive hit.
  final DateTime? vacatingDate;

  /// Unpaid rent from cycles that already ended.
  final MemberOverdue? overdue;

  /// When the member joined, carried through for downloadable reports.
  final DateTime? joiningDate;

  /// True for someone who has left, whose figures are history not dues.
  bool get isVacated => status == 'inactive';

  /// 0..1 fraction of rent collected. Safe when rent is 0.
  double get progress => rent <= 0 ? 0 : (paid / rent).clamp(0.0, 1.0);

  factory SearchMemberHit.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    final cycle = (json['currentCycle'] as Map?)?.cast<String, dynamic>();
    final room = (json['room'] as Map?)?.cast<String, dynamic>();
    final overdue = (json['overdue'] as Map?)?.cast<String, dynamic>();
    return SearchMemberHit(
      matchedOn: '${json['matchedOn'] ?? ''}',
      id: '${json['id']}',
      name: '${json['name']}',
      mobile: '${json['mobile'] ?? ''}',
      aadhaarNumber: '${json['aadhaarNumber'] ?? ''}',
      monthlyRent: asDouble(json['monthlyRent']),
      status: '${json['status'] ?? 'active'}',
      roomId: room == null ? null : '${room['_id']}',
      roomNumber: room == null ? null : '${room['roomNumber']}',
      roomStatus: room == null ? null : '${room['status']}',
      rent: asDouble(cycle?['rent']),
      paid: asDouble(cycle?['paid']),
      pending: asDouble(cycle?['pending']),
      cycleStatus: cycle == null ? 'No period' : '${cycle['status']}',
      dueDate: cycle == null || cycle['dueDate'] == null
          ? null
          : DateTime.tryParse('${cycle['dueDate']}'),
      vacatingDate: json['vacatingDate'] == null
          ? null
          : DateTime.tryParse('${json['vacatingDate']}'),
      overdue: overdue == null ? null : MemberOverdue.fromJson(overdue),
      joiningDate: json['joiningDate'] == null
          ? null
          : DateTime.tryParse('${json['joiningDate']}'),
    );
  }
}

/// The response of /api/landlord/search: one flat list of hits, rooms first.
class SearchResults {
  SearchResults({
    required this.query,
    required this.results,
    required this.roomCount,
    required this.memberCount,
    required this.truncated,
  });

  final String query;
  final List<SearchHit> results;

  /// True totals, so they stay right even when [results] was capped.
  final int roomCount;
  final int memberCount;

  /// True when hits were dropped by the limit, so the caller can say so.
  final bool truncated;

  int get total => roomCount + memberCount;

  factory SearchResults.fromJson(Map<String, dynamic> json) {
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    final hits = (json['results'] as List? ?? []).map((e) {
      final map = (e as Map).cast<String, dynamic>();
      return switch ('${map['type']}') {
        'room' => SearchRoomHit.fromJson(map),
        _ => SearchMemberHit.fromJson(map),
      };
    }).toList();
    return SearchResults(
      query: '${json['query'] ?? ''}',
      results: hits,
      roomCount: asInt(json['roomCount']),
      memberCount: asInt(json['memberCount']),
      truncated: json['truncated'] == true,
    );
  }
}

/// Portfolio totals, as returned by /api/landlord/summary.
///
/// Either one closed period, or - when the request has no range - a running
/// total up to today: rent billed and collected on every cycle that has
/// started, the unpaid part of cycles still running ([due]) and the unpaid part
/// of cycles that already ended ([overdue]).
class LandlordSummary {
  LandlordSummary({
    required this.from,
    required this.to,
    required this.totalRent,
    required this.collected,
    required this.due,
    required this.overdue,
    required this.expense,
    required this.totalRooms,
    required this.totalMembers,
    required this.notYetDue,
    required this.receivedInRange,
    required this.paymentCount,
  });

  /// The range these figures describe, as 'YYYY-MM-DD'. For a till-date
  /// summary [from] is the first cycle's start and [to] is today.
  final String from;
  final String to;

  /// Rent billed over the range (all started cycles, for a till-date summary).
  final double totalRent;

  /// Rent paid against that billed rent.
  final double collected;

  /// Unpaid rent on a cycle that has already started - owed now.
  final double due;

  /// Unpaid rent from cycles that already ended, carried over from earlier
  /// months. Separate from [due] because it is not this period's rent.
  final double overdue;

  /// Expenses booked in this period, from the expense records.
  final double expense;

  final int totalRooms;
  final int totalMembers;

  /// Unpaid rent on a cycle that has not started yet. Reported so [totalRent]
  /// reconciles; deliberately not part of [due].
  final double notYetDue;

  /// Cash received during the period, which is not the same as [collected]
  /// when someone pays an older cycle this month.
  final double receivedInRange;
  final int paymentCount;

  /// Everything still outstanding for this period: due plus rent not yet owed.
  double get outstanding => due + notYetDue;

  /// Collection progress for this period, 0..1. Safe when rent is 0.
  double get collectedFraction =>
      totalRent <= 0 ? 0 : (collected / totalRent).clamp(0.0, 1.0);

  factory LandlordSummary.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    return LandlordSummary(
      from: '${json['from'] ?? ''}',
      to: '${json['to'] ?? ''}',
      totalRent: asDouble(json['totalRent']),
      collected: asDouble(json['collected']),
      due: asDouble(json['due']),
      overdue: asDouble(json['overdue']),
      expense: asDouble(json['expense']),
      totalRooms: asInt(json['totalRooms']),
      totalMembers: asInt(json['totalMembers']),
      notYetDue: asDouble(json['notYetDue']),
      receivedInRange: asDouble(json['receivedInRange']),
      paymentCount: asInt(json['paymentCount']),
    );
  }
}

/// One saved payment transaction.
class PaymentRecord {
  PaymentRecord({
    required this.id,
    required this.amount,
    required this.dateIso,
    required this.method,
    required this.reference,
    required this.notes,
    required this.memberName,
    required this.memberMobile,
    required this.roomNumber,
    required this.periodStartIso,
    required this.periodEndIso,
    this.createdAtIso = '',
    this.allocOverdue,
    this.allocCurrent,
    this.allocations = const [],
  });

  final String id;
  final double amount;
  final String dateIso;
  final String method;
  final String reference;
  final String notes;
  final String memberName;
  final String memberMobile;
  final String roomNumber;
  final String periodStartIso;
  final String periodEndIso;

  /// When the record was saved; [dateIso] alone carries no clock time.
  final String createdAtIso;

  /// Split of [amount] into oldest dues and the current cycle; null when the
  /// payment predates allocation tracking.
  final double? allocOverdue;
  final double? allocCurrent;

  /// Per-cycle credit ledger (empty on payments recorded before it existed).
  /// A spanning payment lists each cycle it cleared, so the card can show the
  /// exact overdue cycle the money went to.
  final List<PaymentAllocation> allocations;

  factory PaymentRecord.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    // Populated docs are Maps; dangling refs arrive as id strings.
    Map<String, dynamic>? asMap(dynamic v) =>
        v is Map ? v.cast<String, dynamic>() : null;
    final member = asMap(json['memberId']);
    final room = asMap(json['roomId']);
    final period = asMap(json['rentPeriodId']);
    return PaymentRecord(
      id: '${json['_id']}',
      amount: asDouble(json['amount']),
      dateIso: '${json['paymentDate']}',
      method: '${json['paymentMethod']}',
      reference: '${json['reference'] ?? ''}',
      notes: '${json['notes'] ?? ''}',
      memberName: member == null ? '-' : '${member['name'] ?? '-'}',
      memberMobile: member == null ? '' : '${member['mobile'] ?? ''}',
      roomNumber: room == null ? '-' : '${room['roomNumber'] ?? '-'}',
      periodStartIso: period == null ? '' : '${period['startDate'] ?? ''}',
      periodEndIso: period == null ? '' : '${period['endDate'] ?? ''}',
      createdAtIso: '${json['createdAt'] ?? ''}',
      allocOverdue: json['allocOverdue'] == null
          ? null
          : asDouble(json['allocOverdue']),
      allocCurrent: json['allocCurrent'] == null
          ? null
          : asDouble(json['allocCurrent']),
      allocations: (json['allocations'] as List? ?? [])
          .map(
            (e) =>
                PaymentAllocation.fromJson((e as Map).cast<String, dynamic>()),
          )
          .toList(),
    );
  }
}

/// One cycle credited by a [PaymentRecord].
class PaymentAllocation {
  PaymentAllocation({
    required this.amount,
    required this.overdue,
    required this.periodStartIso,
    required this.periodEndIso,
  });

  final double amount;
  final bool overdue;
  final String periodStartIso;
  final String periodEndIso;

  factory PaymentAllocation.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return PaymentAllocation(
      amount: asDouble(json['amount']),
      overdue: json['overdue'] == true,
      periodStartIso: '${json['periodStart'] ?? ''}',
      periodEndIso: '${json['periodEnd'] ?? ''}',
    );
  }
}

class PaymentsPage {
  PaymentsPage({
    required this.rows,
    required this.total,
    required this.page,
    required this.pages,
    required this.totalAmount,
  });

  final List<PaymentRecord> rows;
  final int total;
  final int page;
  final int pages;
  final double totalAmount;

  factory PaymentsPage.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    final rows = (json['rows'] as List? ?? []);
    return PaymentsPage(
      rows: rows
          .map(
            (e) => PaymentRecord.fromJson((e as Map).cast<String, dynamic>()),
          )
          .toList(),
      total: asInt(json['total']),
      page: asInt(json['page']),
      pages: asInt(json['pages']),
      totalAmount: asDouble(json['totalAmount']),
    );
  }
}

/// One recorded expense.
class ExpenseRecord {
  ExpenseRecord({
    required this.id,
    required this.type,
    required this.remark,
    required this.amount,
    required this.dateIso,
    this.createdAtIso = '',
  });

  final String id;
  final String type;
  final String remark;
  final double amount;

  /// India calendar day the expense belongs to (date-only ISO).
  final String dateIso;

  /// When the record was saved; [dateIso] alone carries no clock time.
  final String createdAtIso;

  factory ExpenseRecord.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return ExpenseRecord(
      id: '${json['_id']}',
      type: '${json['expenseType']}',
      remark: '${json['remark'] ?? ''}',
      amount: asDouble(json['amount']),
      dateIso: '${json['expenseDate']}',
      createdAtIso: '${json['createdAt'] ?? ''}',
    );
  }
}

/// One page of expense records plus the total of the whole filtered set.
class ExpensesPage {
  ExpensesPage({
    required this.rows,
    required this.total,
    required this.page,
    required this.pages,
    required this.totalAmount,
  });

  final List<ExpenseRecord> rows;
  final int total;
  final int page;
  final int pages;

  /// Sum of [rows]'s matches across every page, not just this page.
  final double totalAmount;

  factory ExpensesPage.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    final rows = (json['rows'] as List? ?? []);
    return ExpensesPage(
      rows: rows
          .map(
            (e) => ExpenseRecord.fromJson((e as Map).cast<String, dynamic>()),
          )
          .toList(),
      total: asInt(json['total']),
      page: asInt(json['page']),
      pages: asInt(json['pages']),
      totalAmount: asDouble(json['totalAmount']),
    );
  }
}

/// One rent period of a member (payment target picker).
class MemberPeriod {
  MemberPeriod({
    required this.id,
    required this.startIso,
    required this.endIso,
    required this.rent,
    required this.paid,
    required this.pending,
    required this.status,
    this.isClosed = false,
    this.started = true,
  });

  final String id;
  final String startIso;
  final String endIso;
  final double rent;
  final double paid;
  final double pending;
  final String status;

  /// A closed cycle cannot accept payments, so it never appears in the
  /// allocation waterfall.
  final bool isClosed;

  /// False for a cycle that has not begun yet. Its rent is not owed, which is
  /// why the server reports it as 'Upcoming' rather than 'Pending'.
  final bool started;

  /// True when this cycle's rent is not owed yet.
  bool get isUpcoming => !started;

  factory MemberPeriod.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return MemberPeriod(
      id: '${json['_id']}',
      startIso: '${json['startDate']}',
      endIso: '${json['endDate']}',
      rent: asDouble(json['rentAmount']),
      paid: asDouble(json['paidAmount']),
      pending: asDouble(json['pendingAmount']),
      status: '${json['status']}',
      isClosed: json['isClosed'] == true,
      // Absent on older responses, where every period was treated as started.
      started: json['started'] != false,
    );
  }
}

/// Full member profile for the Member Details page: personal info,
/// rent periods and money totals (due + overdue computed on-device).
class MemberProfile {
  MemberProfile({
    required this.member,
    required this.periods,
    required this.outstanding,
    required this.due,
    required this.overdue,
    required this.notYetDue,
    required this.paidTotal,
    required this.totalBilled,
    required this.totalCollected,
    required this.waivedAmount,
    required this.roomNumber,
  });

  final Map<String, dynamic> member;
  final List<MemberPeriod> periods;

  /// Everything owed on cycles that have begun: [due] + [overdue].
  final double outstanding;

  /// Rent owed right now, on the cycle running today.
  final double due;

  /// Unpaid rent from cycles that already ended. Disjoint from [due], so the
  /// two are never added together.
  final double overdue;

  /// Rent for a cycle that has not started yet. Not owed, so kept out of
  /// [due] and [overdue] and shown separately.
  final double notYetDue;

  final double paidTotal;

  /// Original rent billed across the member's whole stay.
  final double totalBilled;

  /// Cash collected from this member.
  final double totalCollected;

  /// Debt written off by the landlord.
  final double waivedAmount;

  final String roomNumber;

  /// Everything owed right now: [due] + [overdue]. Derived rather than read, so
  /// it can never drift from the two rows above it. A cycle whose due date is
  /// still in the future is in neither, and so not in here.
  double get totalDue => due + overdue;

  String get id => '${member['_id']}';
  String get name => '${member['name']}';
  String get mobile => '${member['mobile'] ?? ''}';
  String get aadhaar => '${member['aadhaarNumber'] ?? ''}';
  String get parentName => '${member['parentName'] ?? ''}';
  String get parentMobile => '${member['parentMobile'] ?? ''}';

  /// Free-form notes kept on the member. The server appends the note typed
  /// while vacating or waiving debt with a `[Vacated]` / `[Waived]` tag.
  String get notes => '${member['notes'] ?? ''}';

  String get status => '${member['status'] ?? 'active'}';
  bool get isActive => status.toLowerCase() == 'active';
  DateTime? get vacatingDate => _asDate(member['vacatingDate']);

  String? get avatarUrl => member['avatarUrl'] as String?;
  String? get aadhaarFrontUrl => member['aadhaarFrontUrl'] as String?;
  String? get aadhaarBackUrl => member['aadhaarBackUrl'] as String?;
  String get kycStatus => '${member['kycStatus'] ?? 'pending_documents'}';
  bool get documentsComplete => member['documentsComplete'] == true;
  bool get hasAvatar =>
      (member['avatar'] is Map) && ((member['avatar'] as Map)['path'] != null);
  bool get hasAadhaarFront =>
      (member['aadhaarFront'] is Map) &&
      ((member['aadhaarFront'] as Map)['path'] != null);
  bool get hasAadhaarBack =>
      (member['aadhaarBack'] is Map) &&
      ((member['aadhaarBack'] as Map)['path'] != null);

  double get monthlyRent {
    final v = member['monthlyRent'];
    return v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
  }

  DateTime? get rentStartDate => _asDate(member['rentStartDate']);
  DateTime? get joiningDate => _asDate(member['joiningDate']) ?? rentStartDate;

  static DateTime? _asDate(dynamic v) =>
      v == null ? null : DateTime.tryParse('$v');

  /// The period covering today, else the latest started one. Never a cycle
  /// that has not begun, which would report next month's rent as current.
  MemberPeriod? get current {
    final now = DateTime.now();
    final day = DateTime(now.year, now.month, now.day);
    for (final p in periods) {
      final s = DateTime.tryParse(p.startIso);
      final e = DateTime.tryParse(p.endIso);
      if (s == null || e == null) continue;
      if (!day.isBefore(DateTime(s.year, s.month, s.day)) &&
          !day.isAfter(DateTime(e.year, e.month, e.day))) {
        return p;
      }
    }
    final started = periods.where((p) {
      final s = DateTime.tryParse(p.startIso);
      return s != null && !DateTime(s.year, s.month, s.day).isAfter(day);
    }).toList();
    if (started.isNotEmpty) return started.first;
    return null;
  }

  factory MemberProfile.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    final member = (json['member'] as Map? ?? {}).cast<String, dynamic>();
    final periods = ((json['periods'] as List? ?? []).cast<Map>())
        .map((e) => MemberPeriod.fromJson(e.cast<String, dynamic>()))
        .toList();
    final room = (json['room'] as Map?)?.cast<String, dynamic>();
    // Before the server sent the split, it sent only outstanding and
    // futurePending. Fall back to those so an older response still reads right.
    final notYetDue = asDouble(json['notYetDue'] ?? json['futurePending']);
    final due = asDouble(json['due']);
    final overdue = asDouble(json['overdue']);
    final outstanding = asDouble(json['outstanding']) > 0
        ? asDouble(json['outstanding'])
        : due + overdue;
    final paidTotal = asDouble(json['paidTotal']);
    return MemberProfile(
      member: member,
      periods: periods,
      outstanding: outstanding,
      due: due,
      overdue: overdue,
      notYetDue: notYetDue,
      paidTotal: paidTotal,
      totalBilled: asDouble(json['totalBilled']),
      totalCollected: asDouble(json['totalCollected'] ?? json['paidTotal']),
      waivedAmount: asDouble(json['waivedAmount']),
      roomNumber: '${room?['roomNumber'] ?? ''}',
    );
  }
}

/// One former tenant in the Account > Vacated Members list.
class VacatedMember {
  VacatedMember({
    required this.id,
    required this.name,
    required this.mobile,
    required this.roomId,
    required this.roomNumber,
    required this.vacatingDate,
    required this.monthlyRent,
    required this.totalBilled,
    required this.totalCollected,
    required this.waivedAmount,
    required this.stillToCollect,
  });

  final String id;
  final String name;
  final String mobile;
  final String roomId;
  final String roomNumber;
  final DateTime? vacatingDate;
  final double monthlyRent;
  final double totalBilled;
  final double totalCollected;
  final double waivedAmount;
  final double stillToCollect;

  factory VacatedMember.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    return VacatedMember(
      id: '${json['_id']}',
      name: '${json['name'] ?? ''}',
      mobile: '${json['mobile'] ?? ''}',
      roomId: '${json['roomId'] ?? ''}',
      roomNumber: '${json['roomNumber'] ?? '-'}',
      vacatingDate: json['vacatingDate'] == null
          ? null
          : DateTime.tryParse('${json['vacatingDate']}'),
      monthlyRent: asDouble(json['monthlyRent']),
      totalBilled: asDouble(json['totalBilled']),
      totalCollected: asDouble(json['totalCollected']),
      waivedAmount: asDouble(json['waivedAmount']),
      stillToCollect: asDouble(json['stillToCollect']),
    );
  }
}

/// Payload for the Vacated Members page.
class VacatedMembersReport {
  VacatedMembersReport({
    required this.members,
    required this.memberCount,
    required this.totalBilled,
    required this.totalCollected,
    required this.waivedAmount,
    required this.totalStillToCollect,
  });

  final List<VacatedMember> members;
  final int memberCount;
  final double totalBilled;
  final double totalCollected;
  final double waivedAmount;
  final double totalStillToCollect;

  factory VacatedMembersReport.fromJson(Map<String, dynamic> json) {
    double asDouble(dynamic v) =>
        v is num ? v.toDouble() : double.tryParse('$v') ?? 0;
    int asInt(dynamic v) => v is int ? v : int.tryParse('$v') ?? 0;
    final summary = (json['summary'] as Map? ?? {}).cast<String, dynamic>();
    final rows = (json['members'] as List? ?? [])
        .map((e) => VacatedMember.fromJson((e as Map).cast<String, dynamic>()))
        .toList();
    return VacatedMembersReport(
      members: rows,
      memberCount: asInt(summary['memberCount']),
      totalBilled: asDouble(summary['totalBilled']),
      totalCollected: asDouble(summary['totalCollected']),
      waivedAmount: asDouble(summary['waivedAmount']),
      totalStillToCollect: asDouble(summary['totalStillToCollect']),
    );
  }
}
