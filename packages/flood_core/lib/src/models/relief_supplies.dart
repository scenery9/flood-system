/// The standard relief-centre supply list, with the study behind each item.
/// Items with an [ReliefSupply.amount] are counted against the people at a
/// centre (see ResourceService.supplyCheck); the rest are tracked as stock only.
library;

/// How an amount is counted.
enum SupplyPer {
  personDay, // each person, each day (water, rice)
  person, // each person, once per stay (blanket, mattress)
  padUser, // each person who needs sanitary pads, once per stay; people who did not register count as half
  elderlyDay, // each person aged 60+, each day (soft food)
  babyDay, // each baby or toddler (0-3), each day (diapers, infant cereal)
  family, // each family that asked for it, once per stay (paracetamol)
  mobility, // each person who uses a wheelchair or walking aid
}

enum SupplyGroup { water, food, softFood, bedding, hygiene, baby, health, clothing, mobility }

/// How a centre feeds people. Cooked: the kitchen cooks from dry food
/// (rice, canned food, oil...). Meal packs: cooked meals are delivered.
/// Only the food for the chosen way gets a target.
enum FoodPlan { cook, mealPacks }

/// A published source. [doi] is printed as given by the publisher.
class Evidence {
  const Evidence(this.key, this.cite, this.doi, this.finding);
  final String key;
  final String cite;
  final String doi;
  final String finding;
}

/// A pack the supply usually comes in, e.g. a 10 kg bag of rice.
class PackSize {
  const PackSize(this.size, this.name, this.nameMs);
  final double size; // in the supply's unit
  final String name;
  final String nameMs;
}

class ReliefSupply {
  const ReliefSupply(this.id, this.name, this.nameMs, this.unit, this.group,
      {this.amount, this.per, required this.why, this.note, this.packs = const [], this.plan});
  final String id;
  final String name;
  final String nameMs;
  final String unit;
  final SupplyGroup group;

  /// Amount needed per [per]. Null: tracked as stock only, no target.
  final double? amount;
  final SupplyPer? per;

  /// Keys into [ReliefSupplies.evidence].
  final List<String> why;

  /// Handling advice from the studies, shown to staff.
  final String? note;

  /// Packs it comes in; the dashboard shows the need in packs too.
  final List<PackSize> packs;

  /// Food counted only for this way of feeding people (null: always).
  final FoodPlan? plan;

  bool get counted => amount != null;
}

class ReliefSupplies {
  static const evidence = [
    Evidence('radzuan2025ops',
        'Radzuan & Abdul Latib (2025). Identifying operational management practices in temporary evacuation centres (PPS) for flood victims in Malaysia. Int. J. Academic Research in Business and Social Sciences 15(7), 257-269.',
        '10.6007/IJARBSS/v15-i7/25700',
        'PPS Kuala Nerus, 12 evacuees: tents, mattresses, mats, blankets, baby diapers and toiletries given on arrival; meals three times a day; paracetamol and a medical team; help through the registration counter; toilets got worse as numbers grew; big families and older people found spaces too small; asked for special food for health problems and children.'),
    Evidence('radzuan2025psy',
        'Radzuan & Abdul Latib (2025). The impact of the temporary evacuation centre (PPS) management system on the psychosocial well-being of flood victims. Int. J. Academic Research in Business and Social Sciences 15(7).',
        '10.6007/IJARBSS/v15-i7/25699',
        'Food, water, bedding, medicine and visible security calmed evacuees; crowding and no privacy wore down parents with infants, older people, single mothers and people with special needs.'),
    Evidence('safajou2023',
        'Safajou et al. (2023). Reproductive health challenges during a flood: a qualitative study. Nursing Open.',
        '10.1002/nop2.2044',
        'Women in floods lacked basic women\'s health items; formula handed out without a plan led to misuse and mothers stopping breastfeeding.'),
    Evidence('almamun2025',
        'Al-Mamun et al. (2025). Menstrual hygiene management in flood-affected Bangladesh. Frontiers in Public Health 13, 1538447.',
        '10.3389/fpubh.2025.1538447',
        'Shelters ran out of sanitary pads and soap (women used newspaper and rags); handing out pads in public shamed women; kits should come on time and privately.'),
    Evidence('goel2026',
        'Goel et al. (2026). Maternal and child health challenges during and after flooding: a qualitative study in Makassar, Indonesia. BMC Public Health 26, 2635.',
        '10.1186/s12889-026-28076-8',
        'Floodwater contaminated piped and well water; meal variety dropped; mothers ranked timely food staple distribution as the most useful help.'),
    Evidence('balasuriya2024',
        'Balasuriya et al. (2024). Experiences of communities living in shelters during the 2022 eastern Kentucky floods. Disaster Medicine and Public Health Preparedness 18, e309.',
        '10.1017/dmp.2024.136',
        '61 shelter households: 62% nightmares, 27% depressed nearly every day, 36% could not reach mental health help: shelters need a counselling contact.'),
    Evidence('sakamoto2024',
        'Sakamoto et al. (2024). Meals in shelters during Noto Peninsula earthquakes are deficient in energy and protein for older adults vulnerable to the disaster: challenges and responses. Nutrients 16(12), 1904.',
        '10.3390/nu16121904',
        '700 evacuees, 65% aged 65+: the 10 shelter meals gave about 1,295 kcal and 47.8 g protein a day, too little for older adults, especially men. Plan full energy and extra protein; do not rely on bread, rice balls and instant food alone.'),
    Evidence('sakamoto2024b',
        'Sakamoto et al. (2024). Amino acid and essential fatty acid in evacuation shelter food in the Noto Peninsula earthquake. Nutrients 16(23), 4185.',
        '10.3390/nu16234185',
        'All 11 shelter foods had poor protein quality (DIAAS below 1.00) and under 40% of the essential fats needed; protein loss is a risk after a week in a shelter. Add fish, eggs, milk and oil.'),
    Evidence('kennedy2026',
        'Kennedy et al. (2026). Feeding the youngest in crises: infant and young child feeding preparedness in high-income settings. Proceedings of the Nutrition Society, 1-8.',
        '10.1017/S0029665126102171',
        'Formula was often handed out without a needs check, undermining breastfeeding; ready-made baby foods were often the wrong age, ultra-processed or culturally unsuitable.'),
    Evidence('bilgin2024',
        'Bilgin & Karabayir (2024). Infant and young child feeding in emergencies: a narrative review. Turkish Archives of Pediatrics 59(2).',
        '10.5152/TurkArchPediatr.2024.23184',
        'Support breastfeeding; give formula only after individual assessment, from one controlled source; from 6 months start complementary food that is nutritious and stored, prepared and served safely.'),
    Evidence('sato2025',
        'Sato et al. (2025). What Japan can learn from Canada\'s guidelines on food and nutritional support during emergencies: a scoping review. Urban Resilience and Sustainability 3(2), 119-153.',
        '10.3934/urs.2025006',
        'Shelter food plans must cover people with swallowing problems (soft, thickened food), food allergies, infants and chronic illness, not one menu for all.'),
    Evidence('sphere2018',
        'Sphere Association (2018). The Sphere Handbook: Humanitarian Charter and Minimum Standards in Humanitarian Response, 4th ed.',
        '10.3362/9781908176707',
        'Foundational standard: 2.5-3 litres of drinking water per person per day (15 litres for all uses); food planned at 2,100 kcal per person per day.'),
  ];

  static const _rice = [PackSize(10, '10 kg bag', 'beg 10 kg'), PackSize(5, '5 kg bag', 'beg 5 kg')];

  static const all = [
    ReliefSupply('water', 'Drinking water', 'Air minuman', 'litre', SupplyGroup.water,
        amount: 3, per: SupplyPer.personDay, why: ['sphere2018', 'goel2026', 'radzuan2025psy'],
        packs: [PackSize(1.5, '1.5 L bottle', 'botol 1.5 L'), PackSize(0.5, '500 ml bottle', 'botol 500 ml'), PackSize(5, '5 L bottle', 'botol 5 L')]),
    // Meal packs: when cooked meals are delivered (three a day, Radzuan 2025).
    ReliefSupply('meal', 'Cooked meal packs', 'Makanan bermasak (bungkus)', 'pack', SupplyGroup.food,
        amount: 3, per: SupplyPer.personDay, plan: FoodPlan.mealPacks, why: ['radzuan2025ops', 'sakamoto2024'],
        note: 'Check each pack has fish, egg or meat: shelter meals have been short of protein.'),
    // Cooking at the centre. Rice: 2,100 kcal a day (Sphere) with about 60% from rice
    // = about 1,260 kcal = 350 g of uncooked rice (3.6 kcal per g).
    ReliefSupply('rice', 'Rice', 'Beras', 'kg', SupplyGroup.food,
        amount: 0.35, per: SupplyPer.personDay, plan: FoodPlan.cook, packs: _rice, why: ['sphere2018', 'sakamoto2024', 'goel2026'],
        note: '350 g uncooked rice per person a day: a 10 kg bag feeds about 28 people for a day, a 5 kg bag about 14.'),
    ReliefSupply('canned', 'Canned fish or meat (sardine, tuna, chicken)', 'Ikan atau daging dalam tin (sardin, tuna, ayam)', 'can',
        SupplyGroup.food, amount: 1, per: SupplyPer.personDay, plan: FoodPlan.cook, why: ['sakamoto2024', 'sakamoto2024b'],
        note: 'One 155 g can per person a day gives about 20 g of good protein, the part shelter meals lacked.'),
    ReliefSupply('noodles', 'Instant noodles', 'Mi segera', 'pack', SupplyGroup.food,
        amount: 1, per: SupplyPer.personDay, plan: FoodPlan.cook, why: ['sakamoto2024', 'goel2026'],
        note: 'At most 1 pack per person a day, for breakfast or a quick meal. Not instead of rice and protein.'),
    ReliefSupply('oil', 'Cooking oil', 'Minyak masak', 'litre', SupplyGroup.food,
        amount: 0.025, per: SupplyPer.personDay, plan: FoodPlan.cook, why: ['sakamoto2024b', 'sphere2018'],
        packs: [PackSize(1, '1 L bottle', 'botol 1 L')], note: '25 ml per person a day: a 1 L bottle covers 40 people for a day.'),
    ReliefSupply('sugar', 'Sugar', 'Gula', 'kg', SupplyGroup.food,
        amount: 0.02, per: SupplyPer.personDay, plan: FoodPlan.cook, why: ['sphere2018'],
        packs: [PackSize(1, '1 kg pack', 'pek 1 kg')], note: '20 g per person a day, for drinks and porridge.'),
    ReliefSupply('biscuits', 'Biscuits (plain, cream crackers)', 'Biskut (kosong, krim)', 'pack', SupplyGroup.food,
        amount: 1, per: SupplyPer.personDay, why: ['goel2026'], note: 'A snack between meals, and food for the first hours before the kitchen runs.'),
    // Soft food: elderly, sick and babies.
    ReliefSupply('porridge', 'Soft food: rice porridge or instant oats (elderly, sick)', 'Makanan lembut: bubur nasi atau oat segera (warga emas, sakit)',
        'pack', SupplyGroup.softFood, amount: 2, per: SupplyPer.elderlyDay, why: ['sakamoto2024', 'sato2025'],
        note: '2 packs a day for each person aged 60+, and for anyone sick or with swallowing problems. Cook it soft; add egg, fish or milk for protein.'),
    ReliefSupply('milk_elderly', 'Milk powder or high-protein drink (elderly)', 'Susu tepung atau minuman tinggi protein (warga emas)', 'sachet',
        SupplyGroup.softFood, amount: 1, per: SupplyPer.elderlyDay, why: ['sakamoto2024', 'sakamoto2024b'],
        note: 'One a day for each person aged 60+: older evacuees were short of energy and protein.'),
    ReliefSupply('infant_cereal', 'Soft food for babies 6 months+: infant cereal or mashed porridge', 'Makanan lembut bayi 6 bulan+: bijirin bayi atau bubur lecek',
        'sachet', SupplyGroup.softFood, amount: 2, per: SupplyPer.babyDay, why: ['bilgin2024', 'kennedy2026', 'radzuan2025ops'],
        note: '2 a day for each baby or toddler 6 months to 3 years. Right age, not ultra-processed; prepare with clean water. Babies under 6 months: breastfeed.'),
    ReliefSupply('ors', 'Oral rehydration salts (diarrhoea, fever)', 'Garam pemulihan oral (cirit-birit, demam)', 'sachet', SupplyGroup.softFood,
        why: ['radzuan2025ops', 'goel2026'], note: 'For people sick from dirty water: give with clean water and soft food.'),
    // Bedding.
    ReliefSupply('blanket', 'Blanket', 'Selimut', 'piece', SupplyGroup.bedding,
        amount: 1, per: SupplyPer.person, why: ['radzuan2025ops', 'radzuan2025psy']),
    ReliefSupply('mattress', 'Mattress or bedding roll', 'Tilam atau gulung tidur', 'piece', SupplyGroup.bedding,
        amount: 1, per: SupplyPer.person, why: ['radzuan2025ops', 'radzuan2025psy']),
    ReliefSupply('mat', 'Sleeping mat', 'Tikar', 'piece', SupplyGroup.bedding, why: ['radzuan2025ops']),
    ReliefSupply('tent', 'Family tent', 'Khemah keluarga', 'piece', SupplyGroup.bedding,
        why: ['radzuan2025ops', 'radzuan2025psy'], note: 'One per family gives privacy.'),
    // Hygiene.
    ReliefSupply('toiletries', 'Toiletries (soap, toothbrush, toothpaste)', 'Kelengkapan mandi (sabun, berus gigi, ubat gigi)', 'kit',
        SupplyGroup.hygiene, amount: 1, per: SupplyPer.person, why: ['radzuan2025ops', 'almamun2025']),
    // shortcut: people who did not register count as half needing pads (12 each); drop once every evacuee is registered.
    ReliefSupply('sanitary_pads', 'Sanitary pads', 'Tuala wanita', 'pad', SupplyGroup.hygiene,
        amount: 24, per: SupplyPer.padUser, why: ['almamun2025', 'safajou2023'],
        packs: [PackSize(24, 'pack of 24', 'pek 24')],
        note: '24 pads (one pack) per person who needs them, from the families\' answers. People who did not register count as half (12 pads = half a pack). Record stock in pads. Give privately, not in the public queue.'),
    // Babies.
    ReliefSupply('diapers', 'Baby diapers', 'Lampin bayi', 'piece', SupplyGroup.baby,
        amount: 6, per: SupplyPer.babyDay, why: ['radzuan2025ops'], note: '6 a day is a planning figure: change it to local use.'),
    ReliefSupply('formula', 'Baby formula', 'Susu formula bayi', 'tin', SupplyGroup.baby,
        why: ['safajou2023', 'kennedy2026', 'bilgin2024'],
        note: 'Only after a health check of the baby, from one source, and record who got it: free handouts led mothers to stop breastfeeding.'),
    // Health, clothing, mobility.
    ReliefSupply('first_aid', 'First aid kit', 'Kit pertolongan cemas', 'kit', SupplyGroup.health, why: ['radzuan2025ops']),
    ReliefSupply('paracetamol', 'Paracetamol (500 mg, strip of 10)', 'Parasetamol (500 mg, jalur 10)', 'strip', SupplyGroup.health,
        amount: 1, per: SupplyPer.family, why: ['radzuan2025ops', 'goel2026'],
        note: 'One strip of 10 for each family that asked for paracetamol in "We\'re coming". Children: syrup by weight, ask the medical team.'),
    ReliefSupply('clothes', 'Clothes (kain pelikat, kain batik)', 'Pakaian (kain pelikat, kain batik)', 'set', SupplyGroup.clothing,
        why: ['radzuan2025ops']),
    ReliefSupply('wheelchair', 'Wheelchair', 'Kerusi roda', 'piece', SupplyGroup.mobility,
        amount: 1, per: SupplyPer.mobility, why: ['radzuan2025ops', 'radzuan2025psy']),
  ];

  static ReliefSupply? byId(String id) {
    for (final s in all) {
      if (s.id == id) return s;
    }
    return null;
  }

  static Evidence? source(String key) {
    for (final e in evidence) {
      if (e.key == key) return e;
    }
    return null;
  }
}
