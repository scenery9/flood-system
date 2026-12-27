import 'package:flood_core/flood_core.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:latlong2/latlong.dart';
import 'package:material_ui/material_ui.dart';

import '../app/app_controller.dart';
import '../screens/choose_location_screen.dart';
import '../theme/app_theme.dart';

class MapPin {
  const MapPin({required this.id, required this.at, required this.color, required this.icon, required this.semantics, this.selected = false, this.text, this.callout});
  final String id;
  final GeoPoint at;
  final Color color;
  final IconData icon;
  final String semantics;
  final bool selected;
  final String? text;

  final List<String>? callout;
}

LatLng _ll(GeoPoint p) => LatLng(p.lat, p.lon);

/// Pins are at least 48 x 48. Rotation is off so north stays up.
class AppMap extends StatelessWidget {
  const AppMap({
    super.key,
    required this.you,
    required this.pins,
    required this.youLabel,
    this.route,
    this.straightLine = false,
    this.onPinTap,
    this.legend,
    this.height = 320,
    this.onMapTap,
    this.highlight,
    this.controller,
    this.showYou = true,
    this.locationButton = false,
    this.zoom = 13,
    this.onMoved,
  });
  final GeoPoint you;

  /// Off when [you] is only where the map starts, not the phone's position
  final bool showYou;

  /// Starting zoom when there is only one point to show
  final double zoom;

  /// The place in the middle of the map, each time the map moves
  final ValueChanged<GeoPoint>? onMoved;

  /// Shows the location icon in the bottom-right corner
  final bool locationButton;
  final List<MapPin> pins;
  final String youLabel;
  final List<GeoPoint>? route;

  /// Dotted means direction only, not the road
  final bool straightLine;
  final ValueChanged<String>? onPinTap;
  final Widget? legend;
  final double height;
  final ValueChanged<GeoPoint>? onMapTap;
  final List<GeoPoint>? highlight;
  final MapController? controller;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final c = context.colors;
    final points = [_ll(you), for (final p in pins) _ll(p.at), if (route != null) for (final p in route!) _ll(p)];
    return ClipRRect(
      borderRadius: BorderRadius.circular(kCardRadius),
      child: SizedBox(
        height: height,
        child: Stack(children: [
          FlutterMap(
            mapController: controller,
            options: MapOptions(
              initialCenter: _ll(you),
              initialZoom: zoom,
              onPositionChanged: onMoved == null ? null : (cam, _) => onMoved!(GeoPoint(cam.center.latitude, cam.center.longitude)),
              initialCameraFit: points.length > 1
                  ? CameraFit.coordinates(coordinates: points, padding: EdgeInsets.fromLTRB(40, 48, pins.any((p) => p.callout != null) ? 120 : 40, 40), maxZoom: 16)
                  : null,
              backgroundColor: const Color(0xFFEEF2EA),
              interactionOptions: const InteractionOptions(flags: InteractiveFlag.all & ~InteractiveFlag.rotate),
              onTap: onMapTap == null ? null : (_, ll) => onMapTap!(GeoPoint(ll.latitude, ll.longitude)),
            ),
            children: [
              if (app.deps.showMapTiles)
                TileLayer(
                  urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                  // OpenStreetMap blocks requests without a real app name
                  userAgentPackageName: 'my.fyp.floodprepare',
                ),
              if (route != null && route!.length > 1)
                PolylineLayer(polylines: [
                  Polyline(
                    points: [for (final p in route!) _ll(p)],
                    strokeWidth: straightLine ? 4 : 6,
                    color: highlight != null && highlight!.length > 1 ? c.primary.withValues(alpha: 0.4) : c.primary,
                    pattern: straightLine ? StrokePattern.dotted() : const StrokePattern.solid(),
                  ),
                  if (highlight != null && highlight!.length > 1)
                    Polyline(
                      points: [for (final p in highlight!) _ll(p)],
                      strokeWidth: 9,
                      color: c.primary,
                      borderStrokeWidth: 2,
                      borderColor: Colors.white,
                    ),
                ]),
              MarkerLayer(markers: [
                if (showYou)
                Marker(
                  point: _ll(you),
                  width: 48,
                  height: 48,
                  child: Semantics(
                    label: youLabel,
                    child: Center(
                      child: Container(
                        width: 24,
                        height: 24,
                        decoration: BoxDecoration(
                          color: c.primary,
                          shape: BoxShape.circle,
                          border: Border.all(color: Colors.white, width: 3),
                          boxShadow: [BoxShadow(color: c.primary.withValues(alpha: 0.25), spreadRadius: 8)],
                        ),
                      ),
                    ),
                  ),
                ),
                for (final p in pins)
                  Marker(
                    point: _ll(p.at),
                    width: 56,
                    height: p.text == null ? 56 : 72,
                    child: _Pin(pin: p, onTap: onPinTap == null ? null : () => onPinTap!(p.id)),
                  ),
                // Drawn after the pins so it sits on top
                for (final p in pins)
                  if (p.callout != null)
                    Marker(
                      point: _ll(p.at),
                      width: 196,
                      height: 56,
                      alignment: Alignment.centerRight,
                      child: IgnorePointer(child: ExcludeSemantics(child: _Callout(key: ValueKey('callout-${p.id}'), lines: p.callout!))),
                    ),
              ]),
            ],
          ),
          if (legend != null) Positioned(right: 12, top: 12, child: legend!),
          if (locationButton) const Positioned(right: 8, bottom: 8, child: LocationButton(onMap: true)),
          // Required OpenStreetMap credit
          Positioned(
            left: 8,
            // Stops short of the location icon, so large text wraps instead of covering it
            right: locationButton ? 64 : 8,
            bottom: 8,
            child: Align(
              alignment: Alignment.bottomLeft,
              heightFactor: 1,
              child: GestureDetector(
                onTap: () => app.deps.opener.open(Uri.parse('https://www.openstreetmap.org/copyright')),
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(6)),
                  child: const Text('© OpenStreetMap contributors', style: TextStyle(fontSize: 12, color: Color(0xFF111418))),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

/// Fixed text size because the marker box is fixed.
class _Callout extends StatelessWidget {
  const _Callout({super.key, required this.lines});
  final List<String> lines;

  @override
  Widget build(BuildContext context) => Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: const EdgeInsets.only(left: 26), // clear of the 40 px selected pin
          child: Container(
            constraints: const BoxConstraints(maxWidth: 170),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(8),
              border: Border.all(color: const Color(0xFF111418), width: 1.5),
              boxShadow: const [BoxShadow(color: Color(0x40111418), blurRadius: 6, offset: Offset(0, 2))],
            ),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
              for (var i = 0; i < lines.length; i++)
                Text(lines[i],
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    textScaler: TextScaler.noScaling,
                    style: TextStyle(
                        fontSize: i == 0 ? 13 : 12,
                        fontWeight: i == 0 ? FontWeight.w700 : FontWeight.w500,
                        color: const Color(0xFF111418),
                        fontFeatures: AppText.tabular)),
            ]),
          ),
        ),
      );
}

class _Pin extends StatelessWidget {
  const _Pin({required this.pin, required this.onTap});
  final MapPin pin;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final d = pin.selected ? 40.0 : 32.0;
    return Semantics(
      button: onTap != null,
      selected: pin.selected,
      label: pin.semantics,
      excludeSemantics: true,
      child: GestureDetector(
        key: ValueKey('pin-${pin.id}'),
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          SizedBox(
            height: 56,
            child: Center(
              child: Container(
                width: d,
                height: d,
                decoration: BoxDecoration(
                  color: pin.color,
                  borderRadius: BorderRadius.circular(kCardRadius),
                  border: Border.all(color: pin.selected ? const Color(0xFF111418) : Colors.white, width: 3),
                  boxShadow: const [BoxShadow(color: Color(0x40111418), blurRadius: 6, offset: Offset(0, 2))],
                ),
                child: Icon(pin.icon, color: Colors.white, size: pin.selected ? 22 : 18),
              ),
            ),
          ),
          if (pin.text != null)
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(color: Colors.white.withValues(alpha: 0.9), borderRadius: BorderRadius.circular(4)),
              child: Text(pin.text!,
                  maxLines: 1,
                  textScaler: TextScaler.noScaling,
                  style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700, color: Color(0xFF111418), fontFeatures: AppText.tabular)),
            ),
        ]),
      ),
    );
  }
}
