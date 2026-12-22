part of 'attendance_workspace.dart';

ThemeData _attendanceTheme(BuildContext context) {
  final base = Theme.of(context);
  final dark = base.brightness == Brightness.dark;
  final c = base.colorScheme.copyWith(
    primary: dark ? const Color(0xffb7b5ff) : const Color(0xff5145cd),
    onPrimary: dark ? const Color(0xff26205c) : Colors.white,
    primaryContainer: dark ? const Color(0xff343054) : const Color(0xffefedff),
    surface: dark ? const Color(0xff1a2031) : Colors.white,
    onSurface: dark ? const Color(0xfff2f4ff) : const Color(0xff17213b),
    onSurfaceVariant: dark ? const Color(0xffb6bdd2) : const Color(0xff637088),
    outlineVariant: dark ? const Color(0xff343c52) : const Color(0xffe2e6f0),
  );
  final shape = RoundedRectangleBorder(borderRadius: BorderRadius.circular(12));
  return base.copyWith(
    colorScheme: c,
    scaffoldBackgroundColor:
        dark ? const Color(0xff101521) : const Color(0xfff5f6fb),
    dividerColor: c.outlineVariant,
    iconTheme: IconThemeData(color: c.onSurfaceVariant, size: 20),
    textTheme:
        base.textTheme.apply(bodyColor: c.onSurface, displayColor: c.onSurface),
    textButtonTheme: TextButtonThemeData(
        style: TextButton.styleFrom(
            foregroundColor: c.primary,
            textStyle: base.textTheme.labelLarge
                ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600))),
    filledButtonTheme: FilledButtonThemeData(
        style: FilledButton.styleFrom(
            backgroundColor: c.primary,
            foregroundColor: c.onPrimary,
            shape: shape,
            minimumSize: const Size(48, 48),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 13),
            textStyle: base.textTheme.labelLarge
                ?.copyWith(fontSize: 15, fontWeight: FontWeight.w600))),
    outlinedButtonTheme: OutlinedButtonThemeData(
        style: OutlinedButton.styleFrom(
            foregroundColor: c.onSurface,
            shape: shape,
            minimumSize: const Size(48, 46),
            side: BorderSide(color: c.outlineVariant),
            textStyle: base.textTheme.labelLarge
                ?.copyWith(fontSize: 14, fontWeight: FontWeight.w600))),
  );
}

TextStyle _type(double size,
        {FontWeight weight = FontWeight.w500, Color? color}) =>
    TextStyle(
        fontSize: size,
        fontWeight: weight,
        height: 1.3,
        letterSpacing: size >= 22 ? -.65 : 0,
        color: color);
TextStyle _muted(BuildContext context, [double size = 13]) => _type(size,
    color: Theme.of(context).colorScheme.onSurfaceVariant,
    weight: FontWeight.w400);
const _gap = SizedBox(height: 18);
const _green = Color(0xff128261);
const _orange = Color(0xffbb600f);
const _blue = Color(0xff2866c1);

class _Surface extends StatelessWidget {
  const _Surface(this.child, {this.padding = 22});
  final Widget child;
  final double padding;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    return Container(
        width: double.infinity,
        clipBehavior: Clip.antiAlias,
        decoration: BoxDecoration(
            color: c.surface,
            borderRadius: BorderRadius.circular(20),
            border: Border.all(color: c.outlineVariant),
            boxShadow: const [
              BoxShadow(
                  color: Color(0x06182248),
                  blurRadius: 12,
                  offset: Offset(0, 4))
            ]),
        padding: EdgeInsets.all(MediaQuery.sizeOf(context).width < 500
            ? math.min(padding, 16.0)
            : padding),
        child: Material(type: MaterialType.transparency, child: child));
  }
}

class _Page extends StatelessWidget {
  final Widget? header;
  final List<Widget> main, side;
  final bool sideFirstOnMobile;
  const _Page(
      {this.header,
      required this.main,
      required this.side,
      this.sideFirstOnMobile = false});
  @override
  Widget build(BuildContext context) => LayoutBuilder(builder: (context, box) {
        final wide = box.maxWidth >= 750 &&
            MediaQuery.textScalerOf(context).scale(14) < 19;
        final pad = box.maxWidth >= 1000
            ? 32.0
            : box.maxWidth >= 600
                ? 22.0
                : 16.0;
        Widget stack(List<Widget> items) =>
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              for (final (i, item) in items.indexed) ...[if (i > 0) _gap, item]
            ]);
        return SingleChildScrollView(
            physics: const AlwaysScrollableScrollPhysics(),
            padding: EdgeInsets.fromLTRB(pad, pad * .9, pad, pad + 8),
            child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (header != null) ...[
                    header!,
                    SizedBox(height: wide ? 24 : 16)
                  ],
                  if (wide)
                    Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Expanded(
                              flex: box.maxWidth < 1000 ? 54 : 58,
                              child: stack(main)),
                          SizedBox(width: box.maxWidth < 1000 ? 16 : 22),
                          Expanded(
                              flex: box.maxWidth < 1000 ? 46 : 42,
                              child: stack(side)),
                        ])
                  else
                    stack(sideFirstOnMobile
                        ? [...side, ...main]
                        : [...main, ...side])
                ]));
      });
}

Widget _heading(BuildContext context, String title, {Widget? trailing}) =>
    Row(children: [
      Expanded(child: Text(title, style: _type(18, weight: FontWeight.w700))),
      if (trailing != null) trailing
    ]);
Widget _badge(BuildContext context, String text, {Color? color}) {
  final c = Theme.of(context).colorScheme;
  final tone = color == null
      ? c.primary
      : c.brightness == Brightness.dark
          ? Color.lerp(color, Colors.white, .5)!
          : color;
  return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
          color: tone.withValues(alpha: .10),
          borderRadius: BorderRadius.circular(9)),
      child:
          Text(text, style: _type(12, color: tone, weight: FontWeight.w600)));
}

String _status(AttendanceHome h) => h.weeklyOff
    ? 'Weekly off'
    : h.onBreak
        ? 'On break'
        : h.working
            ? 'On shift'
            : h.record?.isCompleted == true
                ? 'Checked out'
                : h.record?.status.displayName ?? 'Not checked in';

class _Facts extends StatelessWidget {
  const _Facts(this.home, {this.onColor = false});
  final AttendanceHome home;
  final bool onColor;
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final fg = onColor ? Colors.white : c.onSurface;
    final muted = onColor ? const Color(0xffd9ddfb) : c.onSurfaceVariant;
    final worked = home.workedMinutes(home.estimatedNow);
    final entries = [
      (LucideIcons.logIn, 'Check-in', _clock(home.record?.checkInTime)),
      (LucideIcons.logOut, 'Check-out', _clock(home.record?.checkOutTime)),
      (LucideIcons.timer, 'Worked', _hours(worked))
    ];
    return LayoutBuilder(builder: (ctx, box) {
      final roomy =
          box.maxWidth > 410 && MediaQuery.textScalerOf(context).scale(13) < 16;
      return Row(children: [
        for (final (i, item) in entries.indexed) ...[
          if (i != 0)
            Container(
                width: 1,
                height: 36,
                color: onColor ? Colors.white24 : c.outlineVariant),
          Expanded(
              child: Column(children: [
            Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              if (roomy) ...[
                Icon(item.$1, color: muted, size: 15),
                const SizedBox(width: 6)
              ],
              Flexible(
                  child: Text(item.$2,
                      textAlign: TextAlign.center,
                      style: _type(roomy ? 13 : 12, color: muted)))
            ]),
            const SizedBox(height: 6),
            Text(item.$3,
                style:
                    _type(roomy ? 18 : 14, color: fg, weight: FontWeight.w700),
                textAlign: TextAlign.center)
          ]))
        ]
      ]);
    });
  }
}

class _ShiftDetails extends StatelessWidget {
  final AttendanceHome h;
  final bool showOffice;
  const _ShiftDetails(this.h, {this.showOffice = true});
  @override
  Widget build(BuildContext context) {
    final c = Theme.of(context).colorScheme;
    final s = h.shift!;
    final office = h.office!;
    Widget detail(IconData icon, String title, String value) => Padding(
        padding: const EdgeInsets.only(top: 21),
        child: Row(children: [
          Container(
              padding: const EdgeInsets.all(9),
              decoration: BoxDecoration(
                  color: c.primaryContainer,
                  borderRadius: BorderRadius.circular(11)),
              child: Icon(icon, color: c.primary, size: 18)),
          const SizedBox(width: 12),
          Expanded(
              child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                Text(title, style: _muted(context, 12)),
                const SizedBox(height: 3),
                Text(value, style: _type(14, weight: FontWeight.w600))
              ])),
        ]));

    return _Surface(
        Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Wrap(
          alignment: WrapAlignment.spaceBetween,
          crossAxisAlignment: WrapCrossAlignment.center,
          spacing: 12,
          runSpacing: 6,
          children: [
            Text('Shift details', style: _type(18, weight: FontWeight.w700)),
            _badge(context, s.name)
          ]),
      detail(
          LucideIcons.calendarClock,
          s.flexibleStart ? 'Check-in window' : 'Shift hours',
          s.timeWindow +
              (s.flexibleStart
                  ? ' IST'
                  : ' IST · ${s.gracePeriodMinutes} min grace')),
      detail(LucideIcons.hourglass, 'Required hours',
          '${s.durationLabel} per day${s.sundayOff ? " · Sunday off" : ""}'),
      if (showOffice)
        detail(LucideIcons.building2, 'Office',
            '${office.name} · ${office.geofenceRadiusMeters} m radius'),
      if (h.employee.managerName != null)
        detail(LucideIcons.userRound, 'Reporting manager',
            h.employee.managerName!),
      if (h.employee.attendanceOptional) ...[
        _gap,
        Text('Your attendance is optional.', style: _muted(context))
      ],
    ]));
  }
}
