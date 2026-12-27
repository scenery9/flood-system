import 'package:flood_core/flood_core.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/choices.dart';
import '../../widgets/common.dart';
import '../../widgets/skeleton.dart';
import '../../widgets/result_dialog.dart';
import 'family_screen.dart';

/// Only the invite code goes to the server, the family key stays on the phone.
class JoinFamilyScreen extends StatefulWidget {
  const JoinFamilyScreen({super.key, required this.link});
  final String link;

  @override
  State<JoinFamilyScreen> createState() => _JoinFamilyScreenState();
}

class _JoinFamilyScreenState extends State<JoinFamilyScreen> {
  late Future<InvitePreview> _preview;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  AgeGroup _age = AgeGroup.adult;

  /// Null for someone new, else the listed person's id
  String? _who;
  bool _busy = false;
  String? _nameError;

  @override
  void initState() {
    super.initState();
    _preview = _load();
  }

  Future<InvitePreview> _load() async {
    final s = AppScope.read(context).deps.family ?? (throw ValidationException('Family needs the live server'));
    final p = await s.preview(s.readInvite(widget.link));
    if (p.unclaimed.isNotEmpty) _who = p.unclaimed.first.id;
    return p;
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    super.dispose();
  }

  Future<void> _join(InvitePreview p) async {
    final app = AppScope.read(context);
    final nav = Navigator.of(context);
    final picked = p.unclaimed.where((m) => m.id == _who).firstOrNull;
    final me = app.family?.me;
    // Already in this family, so only the key is updated
    final name = picked?.name ?? (p.alreadyIn && me != null ? me.name : _name.text.trim());
    if (name.isEmpty) {
      setState(() => _nameError = context.tr('Type your name', 'Taip nama anda', '请输入您的名字'));
      return;
    }
    setState(() {
      _busy = true;
      _nameError = null;
    });
    final phone = _phone.text.trim();
    final ok = await runFamily(
        context,
        () => app.familyDo((s) => s.join(widget.link,
            myName: name,
            myAge: picked?.age ?? (p.alreadyIn && me != null ? me.age : _age),
            phone: picked == null && phone.isNotEmpty ? phone : null,
            memberId: picked?.id)),
        done: p.alreadyIn
            ? context.tr('Family key updated.', 'Kunci keluarga dikemas kini.', '家庭密钥已更新。')
            : context.tr('You joined ${p.familyName}.', 'Anda menyertai ${p.familyName}.', '您已加入${p.familyName}。'),
        detail: p.alreadyIn ? null : context.tr('You can now see family news here.', 'Anda kini boleh melihat berita keluarga di sini.', '您现在可以在这里看到家庭消息。'),
        // Joining again works with the same link, so leaving is a safe undo
        undo: p.alreadyIn ? null : app.leaveFamily);
    if (!mounted) return;
    setState(() => _busy = false);
    if (ok) nav.pushReplacement(MaterialPageRoute<void>(builder: (_) => const FamilyScreen()));
  }

  String _message(Object? e) {
    final m = AppScope.read(context).familyError;
    if (e is ValidationException) return e.message;
    return m ?? context.tr('Could not open the invite. Check your internet and try again.',
        'Jemputan tidak dapat dibuka. Semak internet anda dan cuba lagi.', '无法打开邀请。请检查网络后重试。');
  }

  @override
  Widget build(BuildContext context) {
    final title = context.tr('Join a family', 'Sertai keluarga', '加入家庭');
    return FutureBuilder<InvitePreview>(
      future: _preview,
      builder: (context, snap) {
        if (snap.connectionState != ConnectionState.done) {
          return SubPage(title: title, children: const [
            Padding(padding: EdgeInsets.only(top: 16), child: SkeletonList(rows: 4)),
          ]);
        }
        if (snap.hasError) {
          return SubPage(title: title, children: [
            const SizedBox(height: kGap),
            _card(context, [
              Text(_message(snap.error), key: const ValueKey('join-error'), style: context.text.bodyLarge),
              const SizedBox(height: kGap),
              OutlinedButton(
                key: const ValueKey('join-retry'),
                onPressed: () => setState(() => _preview = _load()),
                child: Text(context.tr('Try again', 'Cuba lagi', '重试')),
              ),
            ]),
          ]);
        }
        return _body(context, snap.data!);
      },
    );
  }

  Widget _card(BuildContext context, List<Widget> children) => Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppCard(child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: children)),
      );

  Widget _body(BuildContext context, InvitePreview p) {
    final title = context.tr('Join a family', 'Sertai keluarga', '加入家庭');
    final header = _card(context, [
      Row(children: [
        Icon(Icons.family_restroom, color: context.colors.primary, size: 32),
        const SizedBox(width: 12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.familyName, key: const ValueKey('join-family-name'), style: context.text.titleLarge),
            Text(context.tr('${p.people} ${p.people == 1 ? 'person' : 'people'} on the list', '${p.people} orang dalam senarai',
                '名单上有 ${p.people} 人'), style: context.text.bodyMedium),
          ]),
        ),
      ]),
    ]);

    String? stop;
    if (p.oldLink) {
      stop = context.tr('This invite link is old. Ask the family admin to send the newest link.',
          'Pautan jemputan ini sudah lama. Minta admin keluarga hantar pautan terbaharu.', '此邀请链接已过期。请向家庭管理员索取最新链接。');
    } else if (p.inOtherFamily) {
      stop = context.tr('This phone is already in another family. Leave it first (Family > your name > Leave), then open this link again.',
          'Telefon ini sudah dalam keluarga lain. Keluar dahulu (Keluarga > nama anda > Keluar), kemudian buka pautan ini semula.',
          '此手机已在另一个家庭中。请先退出（家人 > 您的名字 > 退出），再打开此链接。');
    } else if (!p.alreadyIn && p.full && p.unclaimed.isEmpty) {
      stop = context.tr('This family already has 10 people. Ask the admin to make space.',
          'Keluarga ini sudah ada 10 orang. Minta admin memberi ruang.', '此家庭已有10人。请管理员腾出名额。');
    }
    if (stop != null) {
      return SubPage(title: title, children: [
        const SizedBox(height: kGap),
        header,
        const SizedBox(height: kGap),
        _card(context, [Text(stop, key: const ValueKey('join-stop'), style: context.text.bodyLarge)]),
      ]);
    }

    if (p.alreadyIn) {
      return SubPage(title: title, children: [
        const SizedBox(height: kGap),
        header,
        const SizedBox(height: kGap),
        _card(context, [
          Text(
              context.tr('You are already in this family. Opening the link updates the family key on this phone, so you can see shared locations.',
                  'Anda sudah dalam keluarga ini. Membuka pautan mengemas kini kunci keluarga pada telefon ini, supaya anda boleh melihat lokasi.',
                  '您已在此家庭中。打开链接会更新此手机上的家庭密钥，以便查看分享的位置。'),
              style: context.text.bodyLarge),
          const SizedBox(height: 16),
          FilledButton(
            key: const ValueKey('join-confirm'),
            onPressed: _busy ? null : () => _join(p),
            child: Text(context.tr('Update key', 'Kemas kini kunci', '更新密钥')),
          ),
        ]),
      ]);
    }

    final newPerson = _who == null;
    return SubPage(title: title, children: [
      const SizedBox(height: kGap),
      header,
      SectionHeader(context.tr('Who are you?', 'Siapakah anda?', '您是谁？')),
      GroupCard(children: [
        for (final m in p.unclaimed)
          RadioListTile<String?>(
            key: ValueKey('join-as-${m.id}'),
            contentPadding: EdgeInsets.zero,
            value: m.id,
            // ignore: deprecated_member_use
            groupValue: _who,
            // ignore: deprecated_member_use
            onChanged: (v) => setState(() => _who = v),
            title: Text(context.tr('I am ${m.name}', 'Saya ${m.name}', '我是${m.name}')),
            subtitle: Text(ageName(context, m.age)),
          ),
        if (!p.full)
          RadioListTile<String?>(
            key: const ValueKey('join-as-new'),
            contentPadding: EdgeInsets.zero,
            value: null,
            // ignore: deprecated_member_use
            groupValue: _who,
            // ignore: deprecated_member_use
            onChanged: (v) => setState(() => _who = null),
            title: Text(p.unclaimed.isEmpty
                ? context.tr('Add me to the list', 'Tambah saya ke senarai', '把我加入名单')
                : context.tr('Someone not on the list', 'Orang yang tiada dalam senarai', '不在名单上的人')),
          ),
      ]),
      if (newPerson)
        Padding(
          padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 0),
          child: AppCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              TextField(
                key: const ValueKey('join-name'),
                inputFormatters: safeText(40),
                controller: _name,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(labelText: context.tr('Your name', 'Nama anda', '您的名字'), errorText: _nameError),
              ),
              Text(context.tr('Age group', 'Kumpulan umur', '年龄组'), style: context.text.labelMedium),
              const SizedBox(height: 8),
              ChoiceBoxes<AgeGroup>(
                keyPrefix: 'join-age',
                values: AgeGroup.values,
                selected: {_age},
                label: (a) => ageName(context, a),
                onTap: (a) => setState(() => _age = a),
              ),
              const SizedBox(height: kGap),
              TextField(
                key: const ValueKey('join-phone'),
                controller: _phone,
                inputFormatters: phoneText,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: context.tr('Phone (optional)', 'Telefon (pilihan)', '电话（可选）'),
                  hintText: '+60123456789',
                  helperText: context.tr('If the admin added your number, the same number links you to that entry',
                      'Jika admin menambah nombor anda, nombor yang sama memautkan anda', '如果管理员已添加您的号码，用同一号码即可对应到该名单'),
                ),
              ),
            ]),
          ),
        ),
      Padding(
        padding: const EdgeInsets.fromLTRB(kMargin, 16, kMargin, 0),
        child: FilledButton(
          key: const ValueKey('join-confirm'),
          onPressed: _busy ? null : () => _join(p),
          child: Text(context.tr('Join ${p.familyName}', 'Sertai ${p.familyName}', '加入${p.familyName}')),
        ),
      ),
      MoreInfo(context.tr(
          'No account needed: this phone is your sign-in. Your location is never shared until you turn it on and choose who sees it.',
          'Tiada akaun diperlukan: telefon ini ialah log masuk anda. Lokasi anda tidak dikongsi sehingga anda menghidupkannya dan memilih siapa yang melihat.',
          '无需账号：这部手机就是您的登录。在您开启并选择可见的人之前，您的位置不会被分享。')),
    ]);
  }
}
