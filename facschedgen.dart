/// FacultyScheduler for Dart and Flutter (pure Dart, no dependencies).
///
/// ```dart
/// final sch = FacultyScheduler(
///   context: SchedulerContext(semester: '1st Semester', academicYear: '2026-2027',
///       campus: 'Main Campus', department: 'Engineering'), // all optional
///   faculty: [
///     Faculty('Lemuel Diergos', priorityRoom: 'T43', subjects: [
///       Subject('ELX322', 'Industrial Robotics', lecture: 3, laboratory: 3),
///     ]),
///   ],
///   rooms: [
///     Room('T43', type: 'Regular Classroom'),
///     Room('Robotics Laboratory 1', type: 'Robotics Laboratory'),
///   ],
///   settings: SchedulerSettings(
///     days: ['Mon', 'Tue', 'Wed', 'Thu'],
///     sessions: [TimeRange.parse('07:00', '12:00'), TimeRange.parse('12:30', '18:00')],
///     overloadRanges: [TimeRange.parse('18:00', '20:00')],
///     breaks: [TimeRange.parse('10:00', '10:15', label: 'Morning break')],
///   ),
/// );
/// final result = sch.generate(); // schedule, unscheduled, conflicts, summary
/// ```
library faculty_scheduler;

import 'dart:math';

/// "07:30" or "7:30 PM" -> minutes after midnight.
int toMinutes(String t) {
  final m = RegExp(r'^(\d{1,2}):(\d{2})\s*(am|pm)?$', caseSensitive: false).firstMatch(t.trim());
  if (m == null) throw FormatException('Bad time: $t');
  var h = int.parse(m.group(1)!);
  final ap = m.group(3);
  if (ap != null) {
    h = h % 12;
    if (ap.toLowerCase() == 'pm') h += 12;
  }
  return h * 60 + int.parse(m.group(2)!);
}

/// Minutes -> "HH:MM" (24 hour).
String formatTime(int m) => '${(m ~/ 60).toString().padLeft(2, '0')}:${(m % 60).toString().padLeft(2, '0')}';

/// A time window, optionally limited to one day and optionally labelled (breaks).
class TimeRange {
  final String? day;
  final int start, end;
  final String label;
  const TimeRange(this.start, this.end, {this.day, this.label = ''});
  factory TimeRange.parse(String start, String end, {String? day, String label = ''}) =>
      TimeRange(toMinutes(start), toMinutes(end), day: day, label: label);
  bool fits(String d, int st, int en) => (day == null || day == d) && st >= start && en <= end;
}

bool _fits(List<TimeRange>? rs, String d, int st, int en) => rs == null || rs.any((r) => r.fits(d, st, en));

class Subject {
  final String code, name;
  final double lecture, laboratory;
  final String? labRoomType;
  final bool allowOverload;
  const Subject(this.code, this.name, {this.lecture = 0, this.laboratory = 0, this.labRoomType, this.allowOverload = true});
}

class Faculty {
  final String name;
  final String? priorityRoom;
  final List<Subject> subjects;
  final List<TimeRange>? availableTimes;
  final String? department;
  Faculty(this.name, {this.priorityRoom, this.subjects = const [], this.availableTimes, this.department});
  double get totalHours => subjects.fold(0.0, (a, s) => a + s.lecture + s.laboratory);
}

class Room {
  final String name, type;
  final int? capacity;
  final bool available;
  final List<TimeRange>? availableTimes;
  final String? campus;
  Room(this.name, {this.type = 'Regular Classroom', this.capacity, this.available = true, this.availableTimes, this.campus});
  bool get isLab => RegExp('laborator', caseSensitive: false).hasMatch(type);
}

/// Subjects whose "code name" matches [pattern] may ONLY use [days] (e.g. NSTP on Saturday).
class SpecialDay {
  final RegExp re;
  final List<String> days;
  SpecialDay(String pattern, this.days) : re = RegExp(pattern, caseSensitive: false);
}

/// Maps subject keywords to the laboratory room type they need.
class LabRule {
  final RegExp re;
  final String type;
  LabRule(String pattern, this.type) : re = RegExp(pattern, caseSensitive: false);
}

class SchedulerSettings {
  final List<String> days;
  final List<TimeRange> sessions, overloadRanges, breaks;
  final List<SpecialDay> specialDays;
  final List<LabRule> labRules;
  final double maxBlockHours;
  final int slotMinutes;
  SchedulerSettings({
    List<String>? days,
    List<TimeRange>? sessions,
    List<TimeRange>? overloadRanges,
    List<TimeRange>? breaks,
    List<SpecialDay>? specialDays,
    List<LabRule>? labRules,
    this.maxBlockHours = 3,
    this.slotMinutes = 15,
  })  : days = days ?? ['Mon', 'Tue', 'Wed', 'Thu'],
        sessions = sessions ?? [TimeRange.parse('07:00', '12:00'), TimeRange.parse('12:30', '18:00')],
        overloadRanges = overloadRanges ?? [TimeRange.parse('18:00', '20:00')],
        breaks = breaks ??
            [
              TimeRange.parse('10:00', '10:15', label: 'Morning break'),
              TimeRange.parse('15:30', '15:45', label: 'Afternoon break'),
            ],
        specialDays = specialDays ?? [SpecialDay('NSTP', ['Sat'])],
        labRules = labRules ??
            [
              LabRule(r'robot', 'Robotics Laboratory'),
              LabRule(r'program|\bweb\b|database|network|microcontroller|computer|\bict', 'Computer Laboratory'),
              LabRule(r'electr|circuit|digital|\bcad\b', 'Electronics Laboratory'),
            ];
}

/// Term and organisation info echoed in results and CSV.
/// If [campus] is set, rooms of another campus are ignored; if [department] is set, faculty of another department are ignored
/// (rooms/faculty with no campus/department are always kept).
class SchedulerContext {
  final String semester, academicYear, campus, department;
  const SchedulerContext({this.semester = '', this.academicYear = '', this.campus = '', this.department = ''});
}

class ScheduleEntry {
  final int id;
  final String faculty, code, name, kind, day, room; // kind: 'Lecture' | 'Laboratory'
  final int startMin, endMin;
  final bool overload;
  const ScheduleEntry(this.id, this.faculty, this.code, this.name, this.kind, this.day, this.startMin, this.endMin, this.room, this.overload);
  String get start => formatTime(startMin);
  String get end => formatTime(endMin);
  ScheduleEntry copyWith({String? day, int? startMin, int? endMin, String? room, bool? overload}) => ScheduleEntry(
      id, faculty, code, name, kind, day ?? this.day, startMin ?? this.startMin, endMin ?? this.endMin, room ?? this.room, overload ?? this.overload);
  Map<String, dynamic> toJson() => {
        'id': id, 'faculty': faculty, 'code': code, 'name': name, 'kind': kind, 'day': day,
        'start': start, 'end': end, 'room': room, 'overload': overload,
      };
  factory ScheduleEntry.fromJson(Map<String, dynamic> j) => ScheduleEntry(j['id'] as int, j['faculty'] as String, j['code'] as String,
      j['name'] as String, j['kind'] as String, j['day'] as String, toMinutes(j['start'] as String), toMinutes(j['end'] as String),
      j['room'] as String, j['overload'] as bool);
}

class Unscheduled {
  final int id, minutes;
  final String faculty, code, name, kind, reason;
  const Unscheduled(this.id, this.faculty, this.code, this.name, this.kind, this.minutes, this.reason);
  double get hours => minutes / 60;
}

class Conflict {
  final String type, message; // faculty-conflict, room-conflict, time, day, room, availability, hours, subject
  final List<int> ids;
  const Conflict(this.type, this.ids, this.message);
  @override
  String toString() => message;
}

class ScheduleSummary {
  final int subjectsFullyScheduled, subjectsWithUnscheduledParts, conflicts;
  final double lectureHours, laboratoryHours, overloadHours;
  final Map<String, double> overloadByFaculty;
  final List<String> roomsUtilized;
  const ScheduleSummary(this.subjectsFullyScheduled, this.subjectsWithUnscheduledParts, this.lectureHours, this.laboratoryHours,
      this.overloadHours, this.overloadByFaculty, this.conflicts, this.roomsUtilized);
}

class ScheduleResult {
  final List<ScheduleEntry> schedule;
  final List<Unscheduled> unscheduled;
  final List<Conflict> conflicts;
  final ScheduleSummary summary;
  final SchedulerContext context;
  const ScheduleResult(this.schedule, this.unscheduled, this.conflicts, this.summary, this.context);
}

class UpdateResult {
  final bool ok;
  final List<String> errors;
  final ScheduleEntry? entry;
  const UpdateResult(this.ok, this.errors, this.entry);
}

class _Block {
  final String kind;
  final int dur;
  _Block(this.kind, this.dur);
}

class _Job {
  final Faculty f;
  final Subject s;
  final String kind;
  final int dur, idx;
  _Job(this.f, this.s, this.kind, this.dur, this.idx);
}

class _Best {
  final double sc;
  final String day, room;
  final int st, en;
  final bool ov;
  _Best(this.sc, this.day, this.st, this.en, this.room, this.ov);
}

class FacultyScheduler {
  final List<Faculty> faculty;
  final List<Room> rooms;
  final SchedulerSettings settings;
  final SchedulerContext context;
  List<ScheduleEntry> _s = [];
  List<Unscheduled> _u = [];

  FacultyScheduler({required List<Faculty> faculty, required List<Room> rooms, SchedulerSettings? settings, SchedulerContext? context})
      : context = context ?? const SchedulerContext(),
        settings = settings ?? SchedulerSettings(),
        faculty = faculty.where((f) => _matches(f.department, context?.department)).toList(),
        rooms = rooms.where((r) => _matches(r.campus, context?.campus)).toList();

  static bool _matches(String? item, String? wanted) =>
      wanted == null || wanted.isEmpty || item == null || item.isEmpty || item.trim().toLowerCase() == wanted.trim().toLowerCase();

  List<ScheduleEntry> get schedule => List.unmodifiable(_s);
  List<Unscheduled> get unscheduled => List.unmodifiable(_u);

  // ---------- helpers ----------
  SpecialDay? _ruleFor(Subject s) {
    final t = '${s.code} ${s.name}';
    for (final r in settings.specialDays) {
      if (r.re.hasMatch(t)) return r;
    }
    return null;
  }

  String? _needType(Subject s) {
    if (s.labRoomType != null) return s.labRoomType;
    final t = '${s.code} ${s.name}';
    for (final r in settings.labRules) {
      if (r.re.hasMatch(t)) return r.type;
    }
    return null;
  }

  bool _labOk(Room r, Subject s) {
    if (!r.available) return false;
    if (r.type == 'Other') return true;
    final need = _needType(s);
    return r.isLab && (need == null || need == r.type);
  }

  Room? _availRoom(String? name) {
    if (name == null) return null;
    for (final r in rooms) {
      if (r.name == name && r.available) return r;
    }
    return null;
  }

  /// 'regular', 'overload', or null when the slot is not allowed.
  String? _slotType(int st, int en) {
    if (en <= st) return null;
    if (settings.breaks.any((b) => st < b.end && en > b.start)) return null;
    if (settings.sessions.any((r) => st >= r.start && en <= r.end)) return 'regular';
    if (settings.overloadRanges.any((r) => st >= r.start && en <= r.end)) return 'overload';
    return null;
  }

  bool _overlap(ScheduleEntry a, ScheduleEntry b) => a.day == b.day && a.startMin < b.endMin && a.endMin > b.startMin;

  List<_Block> _blocks(Subject s) {
    final out = <_Block>[];
    final maxB = (settings.maxBlockHours * 60).round();
    void add(String kind, double h) {
      var m = (h * 60).round();
      while (m > 0) {
        final d = min(m, maxB);
        out.add(_Block(kind, d));
        m -= d;
      }
    }
    add('Lecture', s.lecture);
    add('Laboratory', s.laboratory);
    return out;
  }

  // ---------- generation ----------
  ScheduleResult generate() {
    final S = <ScheduleEntry>[];
    final U = <Unscheduled>[];
    var id = 1;
    final all = [...settings.sessions, ...settings.overloadRanges];
    final lo = all.map((r) => r.start).reduce(min);
    final hi = all.map((r) => r.end).reduce(max);
    final jobs = <_Job>[];
    var idx = 0;
    for (final f in faculty) {
      for (final s in f.subjects) {
        for (final b in _blocks(s)) {
          jobs.add(_Job(f, s, b.kind, b.dur, idx++));
        }
      }
    }
    jobs.sort((a, b) {
      final la = a.kind == 'Laboratory' ? 1 : 0, lb = b.kind == 'Laboratory' ? 1 : 0;
      if (la != lb) return lb - la;
      if (a.dur != b.dur) return b.dur - a.dur;
      return a.idx - b.idx; // keeps the sort deterministic
    });

    for (final j in jobs) {
      final f = j.f, s = j.s;
      final rule = _ruleFor(s);
      final days = rule != null ? rule.days : settings.days;
      final pr = _availRoom(f.priorityRoom);
      List<Room> order;
      if (j.kind == 'Laboratory') {
        order = rooms.where((r) => _labOk(r, s)).toList();
        if (pr != null && _labOk(pr, s)) order = [pr, ...order.where((r) => r != pr)];
      } else {
        order = [...rooms.where((r) => r.available && !r.isLab), ...rooms.where((r) => r.available && r.isLab)];
        if (pr != null) order = [pr, ...order.where((r) => r != pr)];
      }

      _Best? best;
      for (final ov in [false, true]) {
        if (best != null || (ov && (rule != null || !s.allowOverload))) continue;
        for (final r in order) {
          if (best != null) break;
          for (final d in days) {
            for (var st = lo; st + j.dur <= hi; st += settings.slotMinutes) {
              final en = st + j.dur;
              final t = _slotType(st, en);
              if (t == null || (t == 'overload') != ov) continue;
              if (!_fits(f.availableTimes, d, st, en) || !_fits(r.availableTimes, d, st, en)) continue;
              if (S.any((e) => e.day == d && st < e.endMin && en > e.startMin && (e.faculty == f.name || e.room == r.name))) continue;
              final mine = S.where((e) => e.faculty == f.name && e.day == d).toList();
              final load = mine.fold<int>(0, (a, e) => a + e.endMin - e.startMin) / 60;
              final gap = mine.isEmpty ? 0 : mine.map((e) => st >= e.endMin ? st - e.endMin : e.startMin - en).reduce(min);
              final sc = load * 40 + gap / 6 + st / 60;
              final cur = best;
              if (cur == null || sc < cur.sc) best = _Best(sc, d, st, en, r.name, ov);
            }
          }
        }
      }

      final b = best;
      if (b != null) {
        S.add(ScheduleEntry(id++, f.name, s.code, s.name, j.kind, b.day, b.st, b.en, b.room, b.ov));
      } else {
        final reason = order.isNotEmpty
            ? 'All compatible rooms or faculty time slots are occupied within the permitted days and times'
            : 'No available ${j.kind == 'Laboratory' ? (_needType(s) ?? 'laboratory') + ' room' : 'room'} exists';
        U.add(Unscheduled(id++, f.name, s.code, s.name, j.kind, j.dur, reason));
      }
    }
    _s = S;
    _u = U;
    return result();
  }

  ScheduleResult result() {
    final conflicts = validate();
    final bad = <String>{};
    for (final u in _u) {
      bad.add('${u.faculty}|${u.code}');
    }
    final ov = <String, double>{};
    final used = <String>{};
    double hr(String k) => _s.where((e) => e.kind == k).fold<int>(0, (a, e) => a + e.endMin - e.startMin) / 60;
    for (final e in _s) {
      used.add(e.room);
      if (e.overload) ov[e.faculty] = (ov[e.faculty] ?? 0) + (e.endMin - e.startMin) / 60;
    }
    final total = faculty.fold<int>(0, (a, f) => a + f.subjects.length);
    final summary = ScheduleSummary(total - bad.length, bad.length, hr('Lecture'), hr('Laboratory'),
        ov.values.fold(0.0, (a, b) => a + b), ov, conflicts.length, used.toList());
    return ScheduleResult(schedule, unscheduled, conflicts, summary, context);
  }

  // ---------- validation ----------
  List<Conflict> validate() => _validate(_s, _u);

  List<Conflict> _validate(List<ScheduleEntry> S, List<Unscheduled> U) {
    final I = <Conflict>[];
    for (final e in S) {
      Faculty? f;
      for (final x in faculty) {
        if (x.name == e.faculty) f = x;
      }
      Subject? s;
      if (f != null) {
        for (final x in f.subjects) {
          if (x.code == e.code) s = x;
        }
      }
      Room? r;
      for (final x in rooms) {
        if (x.name == e.room) r = x;
      }
      final g = '${e.faculty} ${e.code} ${e.kind} (${e.day} ${e.start}-${e.end})';
      if (f == null || s == null) {
        I.add(Conflict('subject', [e.id], '$g: subject not found'));
        continue;
      }
      final rule = _ruleFor(s);
      final days = rule != null ? rule.days : settings.days;
      if (!days.contains(e.day)) I.add(Conflict('day', [e.id], '$g: day not allowed for this subject (allowed: ${days.join(', ')})'));
      final t = _slotType(e.startMin, e.endMin);
      if (t == null) {
        I.add(Conflict('time', [e.id], '$g: outside permitted sessions, overlaps lunch/break, or crosses a session boundary'));
      } else if (t == 'overload' && !e.overload) {
        I.add(Conflict('time', [e.id], '$g: regular class placed in the overload period'));
      } else if (t == 'regular' && e.overload) {
        I.add(Conflict('time', [e.id], '$g: marked overload but inside regular hours'));
      }
      if (t == 'overload' && (rule != null || !s.allowOverload)) {
        I.add(Conflict('time', [e.id], '$g: this subject cannot be scheduled as overload'));
      }
      if (!_fits(f.availableTimes, e.day, e.startMin, e.endMin)) {
        I.add(Conflict('availability', [e.id], '$g: outside the faculty available times'));
      }
      if (r == null) {
        I.add(Conflict('room', [e.id], '$g: room not found'));
      } else {
        if (!r.available) I.add(Conflict('room', [e.id], '$g: room ${r.name} is unavailable'));
        if (!_fits(r.availableTimes, e.day, e.startMin, e.endMin)) I.add(Conflict('room', [e.id], '$g: outside room available times'));
        if (e.kind == 'Laboratory' && !_labOk(r, s)) I.add(Conflict('room', [e.id], '$g: room ${r.name} is incompatible with this laboratory'));
      }
    }
    for (var i = 0; i < S.length; i++) {
      for (var j = i + 1; j < S.length; j++) {
        final a = S[i], b = S[j];
        if (!_overlap(a, b)) continue;
        if (a.faculty == b.faculty) {
          I.add(Conflict('faculty-conflict', [a.id, b.id], 'Faculty conflict: ${a.faculty} has ${a.code} and ${b.code} overlapping on ${a.day}'));
        }
        if (a.room == b.room) {
          I.add(Conflict('room-conflict', [a.id, b.id], 'Room conflict: ${a.room} double-booked on ${a.day} (${a.code} / ${b.code})'));
        }
      }
    }
    if (S.isNotEmpty || U.isNotEmpty) {
      for (final f in faculty) {
        for (final s in f.subjects) {
          for (final kind in ['Lecture', 'Laboratory']) {
            final req = ((kind == 'Lecture' ? s.lecture : s.laboratory) * 60).round();
            bool match(String fac, String code, String k) => fac == f.name && code == s.code && k == kind;
            final es = S.where((e) => match(e.faculty, e.code, e.kind)).toList();
            final sum = es.fold<int>(0, (a, e) => a + e.endMin - e.startMin) +
                U.where((u) => match(u.faculty, u.code, u.kind)).fold<int>(0, (a, u) => a + u.minutes);
            if (sum != req) {
              I.add(Conflict('hours', es.map((e) => e.id).toList(), '${f.name} ${s.code} $kind: scheduled ${sum / 60}h but required ${req / 60}h'));
            }
          }
        }
      }
    }
    return I;
  }

  // ---------- manual adjustment, persistence, views ----------
  /// Change day/start/end/room of one entry. Saved only if the result is valid.
  UpdateResult update(int id, {String? day, String? start, String? end, String? room}) {
    final i = _s.indexWhere((e) => e.id == id);
    if (i < 0) return const UpdateResult(false, ['Entry not found'], null);
    final cur = _s[i];
    var next = cur.copyWith(day: day, startMin: start == null ? null : toMinutes(start), endMin: end == null ? null : toMinutes(end), room: room);
    next = next.copyWith(overload: _slotType(next.startMin, next.endMin) == 'overload');
    final trial = [for (var k = 0; k < _s.length; k++) k == i ? next : _s[k]];
    final errs = _validate(trial, _u).where((c) => c.ids.contains(id)).toList();
    if (errs.isNotEmpty) return UpdateResult(false, errs.map((c) => c.message).toList(), cur);
    _s = trial;
    return UpdateResult(true, const [], next);
  }

  /// Restore a saved schedule (e.g. from JSON in local storage / SQLite).
  void load(List<ScheduleEntry> schedule, [List<Unscheduled> unscheduled = const []]) {
    _s = List.of(schedule);
    _u = List.of(unscheduled);
  }

  Map<String, List<ScheduleEntry>> _timetable(bool Function(ScheduleEntry) test) {
    final days = [...settings.days, for (final r in settings.specialDays) ...r.days];
    final o = <String, List<ScheduleEntry>>{for (final d in days) d: <ScheduleEntry>[]};
    final list = _s.where(test).toList()..sort((a, b) => a.startMin.compareTo(b.startMin));
    for (final e in list) {
      o.putIfAbsent(e.day, () => <ScheduleEntry>[]).add(e);
    }
    return o;
  }

  Map<String, List<ScheduleEntry>> facultyTimetable(String name) => _timetable((e) => e.faculty == name);
  Map<String, List<ScheduleEntry>> roomTimetable(String room) => _timetable((e) => e.room == room);

  List<ScheduleEntry> master({String? faculty, String? code, String? room, String? day, String? kind, bool? overload}) => _s
      .where((e) =>
          (faculty == null || e.faculty == faculty) &&
          (code == null || e.code == code) &&
          (room == null || e.room == room) &&
          (day == null || e.day == day) &&
          (kind == null || e.kind == kind) &&
          (overload == null || e.overload == overload))
      .toList();

  /// CSV text; open in Excel or share with the share_plus package.
  String toCsv() {
    String q(Object v) => '"${v.toString().replaceAll('"', '""')}"';
    final rows = ['Faculty,Code,Subject,Type,Day,Start,End,Room,Overload,Semester,Academic Year,Campus,Department'];
    for (final e in master()) {
      rows.add([e.faculty, e.code, e.name, e.kind, e.day, e.start, e.end, e.room, e.overload ? 'Yes' : 'No', context.semester, context.academicYear, context.campus, context.department].map(q).join(','));
    }
    return rows.join('\n');
  }
}

/// Demo data: the five sample faculty and eight sample rooms.
class SampleData {
  static List<Faculty> faculty() => [
        Faculty('Lemuel Diergos', priorityRoom: 'T43', subjects: const [
          Subject('ELX322', 'Industrial Robotics', lecture: 3, laboratory: 3),
          Subject('ELX121', 'Electronics CAD', lecture: 1, laboratory: 3),
          Subject('ELX222', 'Industrial Electronics', lecture: 2, laboratory: 3),
        ]),
        Faculty('Patricia Villarias', subjects: const [
          Subject('GE102', 'Physical Technology', lecture: 3, laboratory: 3),
          Subject('GE101', 'Industrial Physiology', lecture: 1, laboratory: 3),
          Subject('ICT101', 'Programming', lecture: 2, laboratory: 3),
        ]),
        Faculty('Mark Anthony Reyes', priorityRoom: 'T42', subjects: const [
          Subject('ECE101', 'Basic Electronics', lecture: 3, laboratory: 3),
          Subject('ECE102', 'Circuit Analysis', lecture: 3),
          Subject('ECE103', 'Digital Electronics', lecture: 2, laboratory: 3),
        ]),
        Faculty('Angela Mae Santos', subjects: const [
          Subject('ICT201', 'Web Development', lecture: 2, laboratory: 3),
          Subject('ICT202', 'Database Management', lecture: 3, laboratory: 3),
          Subject('GE103', 'Mathematics', lecture: 3),
        ]),
        Faculty('John Michael Cruz', priorityRoom: 'T41', subjects: const [
          Subject('ECE201', 'Microcontroller Systems', lecture: 2, laboratory: 3),
          Subject('ECE202', 'Computer Networks', lecture: 3, laboratory: 3),
          Subject('NSTP101', 'National Service Training Program', lecture: 3),
        ]),
      ];

  static List<Room> rooms() => [
        for (final n in ['T41', 'T42', 'T43', 'T44', 'T45']) Room(n, capacity: 40),
        Room('Computer Laboratory 1', type: 'Computer Laboratory'),
        Room('Electronics Laboratory 1', type: 'Electronics Laboratory'),
        Room('Robotics Laboratory 1', type: 'Robotics Laboratory'),
      ];
}