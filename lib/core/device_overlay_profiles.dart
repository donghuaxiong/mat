// Coordinates are visible alpha-ink bounds, measured and visually checked
// against installed PhotoBy covers. See phase2/overlays/verification.md.
class DeviceOverlayPart {
  const DeviceOverlayPart({
    required this.logoId,
    required this.left,
    required this.top,
    required this.width,
    required this.height,
    this.ink,
  });
  final String logoId;
  final double left, top, width, height;
  final int? ink;
}

class DeviceOverlayProfile {
  const DeviceOverlayProfile({
    required this.sourceCover,
    required this.brandId,
    required this.name,
    required this.parts,
  });
  final String sourceCover, brandId, name;
  final List<DeviceOverlayPart> parts;
  static DeviceOverlayProfile? byCover(String cover) {
    for (final p in deviceOverlayProfiles) {
      if (p.sourceCover == cover) return p;
    }
    return null;
  }
}

const deviceOverlayProfiles = <DeviceOverlayProfile>[
  DeviceOverlayProfile(
    sourceCover: '159-1',
    brandId: 'dji',
    name: "MINI 3 PRO",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-22',
        left: 0.253000923361,
        top: 0.473684210526,
        width: 0.493074792244,
        height: 0.064750692521,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '160-1',
    brandId: 'dji',
    name: "OM 5",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-16',
        left: 0.277931671283,
        top: 0.468599033816,
        width: 0.444136657433,
        height: 0.090407177364,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '161-1',
    brandId: 'dji',
    name: "OSMO POCKET 3",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-4',
        left: 0.180978762696,
        top: 0.792607802875,
        width: 0.640812557710,
        height: 0.063655030801,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '162-1',
    brandId: 'dji',
    name: "OSMO ACTION 5 PRO",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-1',
        left: 0.188365650970,
        top: 0.472991689751,
        width: 0.621421975993,
        height: 0.050554016620,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '163-1',
    brandId: 'dji',
    name: "NEO",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-39',
        left: 0.299815498155,
        top: 0.459833795014,
        width: 0.400369003690,
        height: 0.085872576177,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '164-1',
    brandId: 'dji',
    name: "2025 · OSMO POCKET 3",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-10',
        left: 0.192059095106,
        top: 0.779085872576,
        width: 0.618651892890,
        height: 0.154432132964,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '165-1',
    brandId: 'dji',
    name: "RONIN 4D",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-33',
        left: 0.238227146814,
        top: 0.351108033241,
        width: 0.523545706371,
        height: 0.073407202216,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '166-1',
    brandId: 'dji',
    name: "FPV",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-21',
        left: 0.309936189608,
        top: 0.825484764543,
        width: 0.379216043756,
        height: 0.087950138504,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '167-1',
    brandId: 'dji',
    name: "DJI 标识",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-7',
        left: 0.400369003690,
        top: 0.463988919668,
        width: 0.169741697417,
        height: 0.075484764543,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '168-1',
    brandId: 'dji',
    name: "OSMO POCKET",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-54',
        left: 0.159594095941,
        top: 0.454986149584,
        width: 0.681734317343,
        height: 0.072714681440,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '169-1',
    brandId: 'dji',
    name: "AVATA 2",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-18',
        left: 0.287822878229,
        top: 0.840720221607,
        width: 0.425276752768,
        height: 0.069944598338,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '170-1',
    brandId: 'dji',
    name: "SHOT ON DJI FLIP",
    parts: [
      DeviceOverlayPart(
        logoId: 'dji-logo-38',
        left: 0.292486583184,
        top: 0.781163434903,
        width: 0.415921288014,
        height: 0.129501385042,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '211-1',
    brandId: 'insta360',
    name: "Insta360 款式211",
    parts: [
      DeviceOverlayPart(
        logoId: 'insta360-211',
        left: 0.235918744229,
        top: 0.904432132964,
        width: 0.537857802401,
        height: 0.075484764543,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '212-1',
    brandId: 'insta360',
    name: "Insta360 款式212",
    parts: [
      DeviceOverlayPart(
        logoId: 'insta360-212',
        left: 0.066943674977,
        top: 0.036011080332,
        width: 0.495383194829,
        height: 0.079293628809,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '213-1',
    brandId: 'insta360',
    name: "Insta360 款式213",
    parts: [
      DeviceOverlayPart(
        logoId: 'insta360-213',
        left: 0.080794090489,
        top: 0.059903047091,
        width: 0.483841181902,
        height: 0.039127423823,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '214-1',
    brandId: 'insta360',
    name: "Insta360 × Leica",
    parts: [
      DeviceOverlayPart(
        logoId: 'insta360-214',
        left: 0.164358264081,
        top: 0.877423822715,
        width: 0.666204986150,
        height: 0.084487534626,
      ),
    ],
  ),
  DeviceOverlayProfile(
    sourceCover: '215-1',
    brandId: 'insta360',
    name: "Insta360 款式215",
    parts: [
      DeviceOverlayPart(
        logoId: 'insta360-215',
        left: 0.081876724931,
        top: 0.060773480663,
        width: 0.716651333947,
        height: 0.042127071823,
      ),
    ],
  ),
];
