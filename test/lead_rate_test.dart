import 'package:flutter_test/flutter_test.dart';
import 'package:fomra_ls/models/land_lead.dart';
import 'package:fomra_ls/utils/lead_rate.dart';

const cr = 10000000.0;
const lakh = 100000.0;

LandLead _lead(String terms, {String extent = '4 Acre'}) => LandLead(
      leadId: '1',
      inputSource: InputSource.broker,
      location: '',
      gpsCoordinates: '',
      village: 'Mappedu',
      taluk: '',
      district: '',
      pincode: '',
      surveyNumber: '1',
      landExtent: extent,
      ownerName: '',
      contactDetails: '',
      landType: LandType.agricultural,
      roadWidth: '',
      accessDetails: terms,
      notes: '',
      addedOn: DateTime(2026, 11, 1),
    );

void main() {
  group('readRatePerAcre understands what the team typed', () {
    final cases = <String, double?>{
      '₹3.75 Cr': 3.75 * cr,
      '5 cr per acre': 5 * cr,
      '5': 5 * cr,
      '4.5': 4.5 * cr,
      '5.60': 5.6 * cr,
      '18 CR': 18 * cr,
      '1.5 CR/50 % ADV': 1.5 * cr,
      '1.16 acres @ 15 cr': 15 * cr,
      'Rs. 10 Lakhs per cent': 10 * lakh * 100,
      'Rs. 3500 psf': 3500 * 43560,
      'Rs.2500/ - psf (approved area)': 2500 * 43560,
      '2200': 2200 * 43560,
      '40000000': 4 * cr,
      '₹50 L': 50 * lakh,
      'DISCUSS WITH DIRECT': null,
    };
    cases.forEach((typed, want) {
      test(typed, () {
        final r = readRatePerAcre(typed);
        if (want == null) {
          expect(r, isNull);
        } else {
          expect(r?.perAcre, closeTo(want, 1));
        }
      });
    });

    test('a total for the whole land is kept as the total', () {
      expect(readRatePerAcre('30 cr total extent')?.total, closeTo(30 * cr, 1));
      expect(readRatePerAcre('60 CR OVER ALL')?.total, closeTo(60 * cr, 1));
      expect(readRatePerAcre('Rs. 30 cr (total extent)')?.perAcre, isNull);
    });
  });

  group('LeadRate.of', () {
    test('rate x extent gives the total value', () {
      final r = LeadRate.of(
          _lead('Outright Purchase\nRate per Acre: ₹3.75 Cr', extent: '4.2 Acre'));
      expect(r.shortTerm, 'Outright');
      expect(r.perAcre, closeTo(3.75 * cr, 1));
      expect(r.total, closeTo(3.75 * 4.2 * cr, 10));
      expect(formatRupees(r.total!), '₹15.75 Cr');
    });

    test('a total and the extent give the rate per acre', () {
      final r = LeadRate.of(
          _lead('Outright Purchase\nRate per Acre: 30 cr total extent', extent: '6 Acre'));
      expect(r.perAcre, closeTo(5 * cr, 1));
    });

    test('cents and sq ft extents convert to acres', () {
      expect(LeadRate.of(_lead('', extent: '87 Cent')).acres, closeTo(0.87, 0.01));
      expect(LeadRate.of(_lead('', extent: '43560 Sq. Ft.')).acres, closeTo(1, 0.001));
    });

    test('Rate per Sq. Ft. converts to per acre', () {
      final r = LeadRate.of(_lead(
          'Outright Purchase\nRate per Sq. Ft.: ₹2,500',
          extent: '10000 Sq. Ft.'));
      expect(r.perSqft, 2500);
      expect(r.perAcre, closeTo(2500 * 43560, 1));
      expect(r.total, closeTo(2500 * 10000, 1));
    });

    test('Joint Venture and Marketing keep their own key terms', () {
      final jv = LeadRate.of(_lead(
          'Joint Venture\nAdvance Amount: ₹45 Cr\nSharing Ratio: 60:40 ratio'));
      expect(jv.isRated, isFalse);
      expect(jv.sharingRatio, '60:40 ratio');
      expect(jv.advance, '₹45 Cr');
      final m = LeadRate.of(_lead('Marketing\nNumber of Plots: 110'));
      expect(m.plots, '110');
      expect(m.perAcre, isNull);
    });
  });

  test('formatRupees', () {
    expect(formatRupees(5 * cr), '₹5 Cr');
    expect(formatRupees(3.5 * cr), '₹3.5 Cr');
    expect(formatRupees(45 * lakh), '₹45 L');
    expect(formatRupees(2500), '₹2,500');
    expect(formatRupees(780 * cr), '₹780 Cr');
  });
}
