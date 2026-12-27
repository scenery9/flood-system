import 'package:flood_core/flood_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/app_map.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';

/// The pin stays in the middle and staff move the map under it. Closes with that place, or null when nothing was chosen.
class CentrePinScreen extends StatefulWidget {
  const CentrePinScreen({super.key, required this.name, required this.start});

  /// Empty when the centre has no name yet
  final String name;
  final GeoPoint start;

  @override
  State<CentrePinScreen> createState() => _CentrePinScreenState();
}

class _CentrePinScreenState extends State<CentrePinScreen> {
  static const _pinSize = 56.0;
  final _map = MapController();

  /// Null until staff move the map, so the starting guess is never saved by accident
  GeoPoint? _pin;
  bool _finding = false;

  @override
  void dispose() {
    _map.dispose();
    super.dispose();
  }

  void _moved(GeoPoint at) {
    // The map also reports its first position and plain zooming
    if (_pin == null && distanceKm(at, widget.start) < 0.001) return;
    setState(() => _pin = at);
  }

  Future<void> _usePhone() async {
    final problem = context.tr('Could not find your phone. Turn on location, or move the map.',
        'Tidak dapat mencari telefon anda. Hidupkan lokasi, atau gerakkan peta.');
    setState(() => _finding = true);
    final at = await AppScope.read(context).gpsPoint();
    if (!mounted) return;
    if (at != null) _map.move(LatLng(at.lat, at.lon), 17);
    setState(() {
      _finding = false;
      if (at != null) _pin = at;
    });
    if (at == null) await showProblem(context, problem);
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final near = _pin == null ? null : app.placeNear(_pin!);
    return Scaffold(
      appBar: AppBar(title: Text(context.tr('Set map pin', 'Tetapkan pin peta')), actions: [
        HelpButton(context.tr(
            'Move the map until the pin is at the entrance of the centre, or stand there and use your phone\'s location. The public is guided to this pin, so zoom in and check the road before you save.',
            'Gerakkan peta sehingga pin berada di pintu masuk pusat, atau berdiri di situ dan guna lokasi telefon anda. Orang awam dipandu ke pin ini, jadi zum masuk dan semak jalan sebelum menyimpan.')),
        const SizedBox(width: 4),
      ]),
      body: SafeArea(
        top: false,
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: Stack(alignment: Alignment.center, children: [
              AppMap(
                you: widget.start,
                showYou: false,
                youLabel: '',
                zoom: 16,
                height: double.infinity,
                pins: const [],
                controller: _map,
                onMoved: _moved,
              ),
              // Lifted so the tip, not the middle, marks the place
              IgnorePointer(
                child: Transform.translate(
                  offset: const Offset(0, -_pinSize * 5 / 12),
                  child: Icon(Icons.location_on,
                      key: const ValueKey('pin-middle'),
                      size: _pinSize,
                      color: context.colors.primary,
                      shadows: const [Shadow(color: Color(0x66111418), blurRadius: 6, offset: Offset(0, 2))],
                      semanticLabel: context.tr('Map pin', 'Pin peta')),
                ),
              ),
            ]),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, kGap),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              if (widget.name.isNotEmpty) ...[
                Text(widget.name, style: context.text.titleMedium),
                const SizedBox(height: 4),
              ],
              Text(
                  _pin == null
                      ? context.tr('Move the map to put the pin on the centre.', 'Gerakkan peta untuk meletakkan pin pada pusat.')
                      : near == null
                          ? context.tr('Place chosen.', 'Tempat dipilih.')
                          : context.tr('Near $near', 'Berhampiran $near'),
                  key: const ValueKey('pin-place'),
                  style: context.text.bodyLarge),
              const SizedBox(height: kGap),
              FilledButton(
                key: const ValueKey('pin-save'),
                style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _pin == null || _finding ? null : () => Navigator.of(context).pop(_pin),
                child: Text(context.tr('Use this place', 'Guna tempat ini')),
              ),
              const SizedBox(height: kGap),
              OutlinedButton.icon(
                key: const ValueKey('pin-gps'),
                style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(52)),
                onPressed: _finding ? null : _usePhone,
                icon: const Icon(Icons.my_location),
                label: Text(_finding
                    ? context.tr('Finding your phone…', 'Mencari telefon anda…')
                    : context.tr("I am here, use my phone's location", 'Saya di sini, guna lokasi telefon saya')),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}
