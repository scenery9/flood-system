import 'package:flood_core/flood_core.dart';
import 'package:flutter/services.dart' show Clipboard;
import 'package:material_ui/material_ui.dart';

import '../../app/app_controller.dart';
import '../../theme/app_theme.dart';
import '../../widgets/choices.dart';
import '../../widgets/common.dart';
import '../../widgets/result_dialog.dart';
import '../../widgets/share_sheet.dart';

import 'package:qr_flutter/qr_flutter.dart';

import '../centres/route_screen.dart';
import 'family_check_in_screen.dart';
import 'family_map_screen.dart';
import 'join_family_screen.dart';

String ageName(BuildContext context, AgeGroup a) => switch (a) {
  AgeGroup.baby => context.tr('Baby', 'Bayi', '婴儿'),
  AgeGroup.child => context.tr('Child', 'Kanak-kanak', '儿童'),
  AgeGroup.adult => context.tr('Adult', 'Dewasa', '成人'),
  AgeGroup.elderly => context.tr('Elderly', 'Warga emas', '老人'),
};

/// Runs a family change, then the centre pop-up says what happened (with Undo when given) or why it failed.
Future<bool> runFamily(BuildContext context, Future<void> Function() action, {String? done, String? detail, Future<void> Function()? undo}) {
  final app = AppScope.read(context);
  return saveAndShow(context,
      action: action, done: done, detail: detail, undo: undo, problem: (_) => app.familyError ?? 'Something went wrong. Try again.');
}

/// For family changes that cannot be taken back once sent: nothing is sent until the pop-up closes
Future<bool> holdFamily(BuildContext context, Future<void> Function() send, {required String done, String? detail}) {
  final app = AppScope.read(context);
  return holdAndShow(context,
      send: send, done: done, detail: detail, problem: (_) => app.familyError ?? 'Something went wrong. Try again.');
}

Future<bool> confirm(BuildContext context, String title, String body, String yes) async =>
    await showDialog<bool>(
      context: context,
      builder: (d) => AlertDialog(
        title: Text(title),
        content: Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.of(d).pop(false), child: Text(context.tr('Cancel', 'Batal', '取消'))),
          FilledButton(key: const ValueKey('confirm-yes'), onPressed: () => Navigator.of(d).pop(true), child: Text(yes)),
        ],
      ),
    ) ??
    false;

/// No account, the phone's anonymous sign-in is used.
class FamilyScreen extends StatelessWidget {
  const FamilyScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final f = app.family;
    final title = context.tr('Family', 'Keluarga', '家人');
    if (app.deps.family == null) {
      return SubPage(
        title: title,
        children: [
          const SizedBox(height: kGap),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: kMargin),
            child: AppCard(
              child: Text(
                context.tr(
                  'Family needs the live server. This sample version of the app has no server, so it is off.',
                  'Keluarga memerlukan pelayan langsung. Versi contoh ini tiada pelayan, jadi ia dimatikan.',
                  '家人功能需要在线服务器。此示例版本没有服务器，因此已关闭。',
                ),
                key: const ValueKey('family-off'),
                style: context.text.bodyLarge,
              ),
            ),
          ),
        ],
      );
    }
    if (f == null) return _NoFamily(title: title);
    return RefreshIndicator(
      onRefresh: app.loadFamily,
      child: SubPage(
        title: f.name,
        help: context.tr(
          'Everyone on this list goes to the same relief centre. Add people without a phone too, like babies and grandparents.\n\nYou can share your location with the people you choose, for up to 24 hours. It is sent only while the app is open.',
          'Semua dalam senarai ini ke pusat pemindahan yang sama. Tambah juga yang tiada telefon, seperti bayi dan datuk nenek.\n\nAnda boleh kongsi lokasi dengan orang yang anda pilih, sehingga 24 jam. Ia dihantar hanya semasa aplikasi dibuka.',
          '名单上的人会去同一个疏散中心。也可添加没有手机的家人，如婴儿和祖父母。\n\n您可以与选定的人分享位置，最长24小时。仅在应用开启时发送。',
        ),
        actions: [
          if (f.isAdmin && app.deps.family!.keyOk(f))
            IconButton(
              key: const ValueKey('quick-invite'),
              tooltip: context.tr('Invite family', 'Jemput keluarga', '邀请家人'),
              icon: const Icon(Icons.person_add_alt_1_outlined, size: 26),
              onPressed: () => _invite(context, f),
            ),
        ],
        children: [
          if (!app.deps.family!.keyOk(f)) _KeyNotice(family: f),
          _Shelter(family: f),
          _Members(family: f),
          _LiveLocation(family: f),
          MoreInfo(
            context.tr(
              'No account needed: this phone is your sign-in. If you reinstall the app or change phone, open the family invite link again. Locations are locked on the phone with the family key; the server cannot read them.',
              'Tiada akaun diperlukan: telefon ini ialah log masuk anda. Jika anda memasang semula aplikasi atau menukar telefon, buka pautan jemputan keluarga sekali lagi. Lokasi dikunci pada telefon dengan kunci keluarga; pelayan tidak dapat membacanya.',
              '无需账号：这部手机就是您的登录。如重装应用或换手机，请再次打开家人邀请链接。位置在手机上用家庭密钥加密，服务器无法读取。',
            ),
          ),
        ],
      ),
    );
  }
}

class _NoFamily extends StatelessWidget {
  const _NoFamily({required this.title});
  final String title;

  @override
  Widget build(BuildContext context) => SubPage(
    title: title,
    children: [
      const SizedBox(height: kGap),
      Padding(
        padding: const EdgeInsets.symmetric(horizontal: kMargin),
        child: AppCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(context.tr('Keep your family together', 'Kekalkan keluarga bersama', '让家人在一起'), style: context.text.titleLarge),
              const SizedBox(height: 8),
              Text(
                context.tr(
                  'List up to 10 people, including those without a phone. Register everyone at one relief centre in one go, and share your location with the people you choose, for up to 24 hours.',
                  'Senaraikan sehingga 10 orang, termasuk yang tiada telefon. Daftar semua orang di satu pusat pemindahan sekali gus, dan kongsi lokasi anda dengan orang yang anda pilih, sehingga 24 jam.',
                  '最多列出10人，包括没有手机的家人。一次为所有人登记同一个疏散中心，并与您选择的人分享位置，最长24小时。',
                ),
                style: context.text.bodyLarge,
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                key: const ValueKey('family-create'),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => const _PersonSheet.create(),
                ),
                icon: const Icon(Icons.group_add),
                label: Text(context.tr('Start a family', 'Mula keluarga', '建立家庭')),
              ),
              const SizedBox(height: kGap),
              OutlinedButton.icon(
                key: const ValueKey('family-join'),
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => const _PersonSheet.join(),
                ),
                icon: const Icon(Icons.link),
                label: Text(context.tr('Join with an invite link', 'Sertai dengan pautan jemputan', '用邀请链接加入')),
              ),
            ],
          ),
        ),
      ),
      NoteText(context.tr('No account or password needed.', 'Tiada akaun atau kata laluan diperlukan.', '无需账号或密码。')),
    ],
  );
}

enum _PersonMode { create, join, add }

class _PersonSheet extends StatefulWidget {
  const _PersonSheet.create() : mode = _PersonMode.create;
  const _PersonSheet.join() : mode = _PersonMode.join;
  const _PersonSheet.add() : mode = _PersonMode.add;
  final _PersonMode mode;

  @override
  State<_PersonSheet> createState() => _PersonSheetState();
}

class _PersonSheetState extends State<_PersonSheet> {
  final _name = TextEditingController();
  final _link = TextEditingController();
  final _phone = TextEditingController();
  AgeGroup _age = AgeGroup.adult;
  bool _wheelchair = false;
  bool _busy = false;

  @override
  void dispose() {
    _name.dispose();
    _link.dispose();
    _phone.dispose();
    super.dispose();
  }

  String? _linkError;
  String? _problem;

  Future<void> _submit() async {
    final app = AppScope.read(context);
    final nav = Navigator.of(context);
    if (widget.mode == _PersonMode.join) {
      try {
        app.deps.family!.readInvite(_link.text);
      } on ValidationException catch (e) {
        setState(() => _linkError = e.message);
        return;
      }
      nav.pop();
      await nav.push(MaterialPageRoute<void>(builder: (_) => JoinFamilyScreen(link: _link.text.trim())));
      return;
    }
    final phone = _phone.text.trim().isEmpty ? null : _phone.text.trim();
    final had = {...?app.family?.members.map((m) => m.id)};
    final host = dialogHost(context);
    setState(() => (_busy = true, _problem = null));
    try {
      await (switch (widget.mode) {
        _PersonMode.create => app.familyDo((s) => s.create(myName: _name.text, myAge: _age)),
        _PersonMode.join => Future<void>.value(),
        _PersonMode.add => app.familyDo(
          (s) => s.addMember(app.family!, name: _name.text, age: _age, phone: phone, mobilityAid: _wheelchair),
        ),
      });
    } catch (_) {
      if (mounted) setState(() => (_busy = false, _problem = app.familyError ?? 'Something went wrong. Try again.'));
      return;
    }
    if (!mounted) return;
    // Close first, so the result never sits on top of this sheet
    nav.pop();
    await runFamily(
      // ignore: use_build_context_synchronously
      host,
      () async {},
      done: widget.mode == _PersonMode.add
          ? context.tr('${_name.text.trim()} was added to your family.', '${_name.text.trim()} ditambah ke keluarga anda.', '已把${_name.text.trim()}加入家庭。')
          : context.tr('Your family is ready.', 'Keluarga anda sudah sedia.', '您的家庭已建立。'),
      detail: widget.mode == _PersonMode.add ? context.tr('Age group: ${ageName(context, _age)}', 'Kumpulan umur: ${ageName(context, _age)}', '年龄组：${ageName(context, _age)}') : null,
      undo: widget.mode == _PersonMode.create
          ? app.leaveFamily
          : () async {
              final added = app.family!.members.firstWhere((m) => !had.contains(m.id));
              await app.familyDo((s) => s.removeMember(added.id));
            },
    );
  }

  @override
  Widget build(BuildContext context) {
    final add = widget.mode == _PersonMode.add;
    return Padding(
      padding: EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(switch (widget.mode) {
              _PersonMode.create => context.tr('Start a family', 'Mula keluarga', '建立家庭'),
              _PersonMode.join => context.tr('Join a family', 'Sertai keluarga', '加入家庭'),
              _PersonMode.add => context.tr('Add family member', 'Tambah ahli keluarga', '添加家人'),
            }, style: context.text.titleLarge),
            const SizedBox(height: 16),
            if (widget.mode == _PersonMode.join) ...[
              TextField(
                key: const ValueKey('field-link'),
                controller: _link,
                inputFormatters: safeText(300),
                decoration: InputDecoration(
                  errorText: _linkError,
                  labelText: context.tr('Invite link', 'Pautan jemputan', '邀请链接'),
                  helperText: context.tr(
                    'Paste the link the family admin sent you',
                    'Tampal pautan yang dihantar oleh admin keluarga',
                    '粘贴家庭管理员发给您的链接',
                  ),
                  suffixIcon: IconButton(
                    tooltip: context.tr('Paste', 'Tampal', '粘贴'),
                    icon: const Icon(Icons.content_paste),
                    onPressed: () async {
                      final d = await Clipboard.getData('text/plain');
                      if (d?.text != null) _link.text = d!.text!.trim();
                    },
                  ),
                ),
              ),
              const SizedBox(height: kGap),
            ],
            if (widget.mode != _PersonMode.join) ...[
              TextField(
                key: const ValueKey('field-name'),
                inputFormatters: safeText(40),
                controller: _name,
                maxLength: 40,
                textCapitalization: TextCapitalization.words,
                decoration: InputDecoration(
                  labelText: add ? context.tr('Name', 'Nama', '名字') : context.tr('Your name', 'Nama anda', '您的名字'),
                ),
              ),
              Text(context.tr('Age group', 'Kumpulan umur', '年龄组'), style: context.text.labelMedium),
              const SizedBox(height: 8),
              ChoiceBoxes<AgeGroup>(
                keyPrefix: 'age',
                values: AgeGroup.values,
                selected: {_age},
                label: (a) => ageName(context, a),
                onTap: (a) => setState(() => _age = a),
              ),
            ],
            if (widget.mode == _PersonMode.add) ...[
              const SizedBox(height: kGap),
              TextField(
                key: const ValueKey('field-phone'),
                controller: _phone,
                inputFormatters: phoneText,
                keyboardType: TextInputType.phone,
                decoration: InputDecoration(
                  labelText: context.tr('Phone (optional)', 'Telefon (pilihan)', '电话（可选）'),
                  hintText: '+60123456789',
                  helperText: context.tr(
                    'Leave empty for someone without a phone',
                    'Biarkan kosong untuk yang tiada telefon',
                    '没有手机的家人请留空',
                  ),
                ),
              ),
            ],
            if (add)
              CheckboxListTile(
                key: const ValueKey('field-wheelchair'),
                contentPadding: EdgeInsets.zero,
                value: _wheelchair,
                onChanged: (v) => setState(() => _wheelchair = v ?? false),
                title: Text(context.tr('Uses a wheelchair or walking aid', 'Guna kerusi roda atau alat bantu jalan', '使用轮椅或助行器')),
              ),
            if (_problem != null) _SheetProblem(_problem!),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('person-save'),
              onPressed: _busy ? null : _submit,
              child: Text(switch (widget.mode) {
                _PersonMode.create => context.tr('Start family', 'Mula keluarga', '建立'),
                _PersonMode.join => context.tr('Continue', 'Teruskan', '继续'),
                _PersonMode.add => context.tr('Add', 'Tambah', '添加'),
              }),
            ),
          ],
        ),
      ),
    );
  }
}

/// Why a save failed, shown inside the sheet so the typed details stay
class _SheetProblem extends StatelessWidget {
  const _SheetProblem(this.text);
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(top: 12),
    child: Semantics(
      liveRegion: true,
      child: Text(text, key: const ValueKey('sheet-problem'), style: context.text.bodyLarge!.copyWith(color: const Color(0xFFA8221A))),
    ),
  );
}

class _KeyNotice extends StatelessWidget {
  const _KeyNotice({required this.family});
  final Family family;

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    return Padding(
      padding: const EdgeInsets.fromLTRB(kMargin, kGap, kMargin, 0),
      child: AppCard(
        key: const ValueKey('family-key-notice'),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              family.isAdmin
                  ? context.tr(
                      'This phone does not have the family key, so locations cannot be shown. Make a new invite and send it to everyone again.',
                      'Telefon ini tiada kunci keluarga, jadi lokasi tidak dapat ditunjukkan. Buat jemputan baharu dan hantar kepada semua sekali lagi.',
                      '此手机没有家庭密钥，无法显示位置。请建立新邀请并重新发给所有人。',
                    )
                  : context.tr(
                      'The family key has changed. Open the newest invite link from the family admin to see locations.',
                      'Kunci keluarga telah bertukar. Buka pautan jemputan terbaharu daripada admin keluarga untuk melihat lokasi.',
                      '家庭密钥已更改。请打开管理员发来的最新邀请链接以查看位置。',
                    ),
              style: context.text.bodyLarge,
            ),
            const SizedBox(height: kGap),
            if (family.isAdmin)
              FilledButton.tonal(
                onPressed: () => holdFamily(
                  context,
                  () => app.familyDo((s) => s.renewInvite()),
                  done: context.tr('A new invite will be made.', 'Jemputan baharu akan dibuat.', '将建立新邀请。'),
                  detail: context.tr('The old link will stop working. Tap Undo to keep it.', 'Pautan lama tidak akan berfungsi lagi. Ketik Batal semula untuk menyimpannya.',
                      '旧链接将失效。点撤销可保留。'),
                ),
                child: Text(context.tr('Make a new invite', 'Buat jemputan baharu', '建立新邀请')),
              )
            else
              FilledButton.tonal(
                onPressed: () => showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  showDragHandle: true,
                  builder: (_) => const _PersonSheet.join(),
                ),
                child: Text(context.tr('Open the new link', 'Buka pautan baharu', '打开新链接')),
              ),
          ],
        ),
      ),
    );
  }
}

Future<void> _invite(BuildContext context, Family family) async {
  final app = AppScope.read(context);
  final link = app.deps.family!.inviteLink(family);
  if (link == null) return;
  final title = context.tr('Invite to ${family.name}', 'Jemput ke ${family.name}', '邀请加入${family.name}');
  // Tap and scan need the invite page online, until then the link is pasted
  final tap = app.deps.inviteTapToJoin;
  final how = tap
      ? context.tr('Tap to join:', 'Tekan untuk sertai:', '点击加入：')
      : context.tr('Copy this link, then in FloodReady go to Centres > Family > Join with an invite link, and paste it:',
          'Salin pautan ini, kemudian dalam FloodReady pergi ke Pusat > Keluarga > Sertai dengan pautan jemputan, dan tampal:',
          '复制此链接，然后在FloodReady中前往 中心 > 家人 > 用邀请链接加入，粘贴：');
  final intro = context.tr(
      "Join our family on FloodReady, so we go to the same relief centre and can see each other's location in a flood.",
      'Sertai keluarga kami di FloodReady, supaya kita ke pusat pemindahan yang sama dan nampak lokasi satu sama lain semasa banjir.',
      '加入我们在FloodReady的家庭，水灾时一起去同一个疏散中心并互相看到位置。');
  await showShareSheet(context, '$intro $how\n$link', title: title, header: tap ? _InviteQr(link: '$link') : null);
}

class _Members extends StatelessWidget {
  const _Members({required this.family});
  final Family family;

  @override
  Widget build(BuildContext context) {
    final full = family.members.length >= FamilyService.maxPeople;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(context.tr('Members', 'Ahli', '成员')),
        GroupCard(
          children: [
            for (var i = 0; i < family.members.length; i++)
              _MemberRow(family: family, m: family.members[i], last: !family.isAdmin && i == family.members.length - 1),
            if (family.isAdmin)
              _Row(
                key: const ValueKey('add-member'),
                last: true,
                leading: Icon(Icons.add, color: context.colors.primary),
                title: context.tr('Add family member', 'Tambah ahli keluarga', '添加家人'),
                subtitle: full ? context.tr('Family is full (10 people)', 'Keluarga penuh (10 orang)', '已满（10人）') : null,
                onTap: full
                    ? null
                    : () => showModalBottomSheet<void>(
                        context: context,
                        isScrollControlled: true,
                        showDragHandle: true,
                        builder: (_) => const _PersonSheet.add(),
                      ),
              ),
          ],
        ),
      ],
    );
  }
}

class _InviteQr extends StatelessWidget {
  const _InviteQr({required this.link});
  final String link;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Center(
        child: Semantics(
          label: context.tr('Invite QR code', 'Kod QR jemputan', '邀请二维码'),
          child: Container(
            key: const ValueKey('invite-qr'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(kCardRadius)),
            // Level M still reads with some glare or a crease
            child: QrImageView(data: link, size: 220, errorCorrectionLevel: QrErrorCorrectLevel.M),
          ),
        ),
      ),
      const SizedBox(height: 8),
      Text(
        context.tr(
          'Next to you? Let them scan this with their phone camera. Far away? Send the link below.',
          'Di sebelah anda? Biar mereka imbas dengan kamera telefon. Jauh? Hantar pautan di bawah.',
          '在您身边？让他们用手机相机扫描。距离远？发送下面的链接。',
        ),
        textAlign: TextAlign.center,
        style: context.text.bodyMedium,
      ),
      const SizedBox(height: 8),
      Text(
        context.tr(
          'Only send it to family: anyone with this link can join and see locations shared with them.',
          'Hantar kepada keluarga sahaja: sesiapa dengan pautan ini boleh menyertai.',
          '只发给家人：持有此链接的人都能加入。',
        ),
        textAlign: TextAlign.center,
        style: context.text.bodyMedium!.copyWith(color: context.colors.textMuted),
      ),
      const SizedBox(height: 16),
    ],
  );
}

class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.leading,
    required this.title,
    this.subtitle,
    this.trailing,
    this.onTap,
    this.last = false,
  });
  final Widget leading;
  final String title;
  final String? subtitle;
  final Widget? trailing;
  final VoidCallback? onTap;
  final bool last;

  @override
  Widget build(BuildContext context) => InkWell(
    onTap: onTap,
    child: Container(
      constraints: const BoxConstraints(minHeight: 64),
      padding: const EdgeInsets.symmetric(vertical: 8),
      decoration: BoxDecoration(
        border: last ? null : Border(bottom: BorderSide(color: context.colors.divider)),
      ),
      child: Row(
        children: [
          CircleAvatar(radius: 22, backgroundColor: const Color(0xFFEAF1F8), child: leading),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(title, style: context.text.titleMedium),
                if (subtitle != null) Text(subtitle!, style: context.text.bodyMedium),
              ],
            ),
          ),
          ?trailing,
        ],
      ),
    ),
  );
}

enum _MemberAction { away, home, remove, leave }

class _MemberRow extends StatelessWidget {
  const _MemberRow({required this.family, required this.m, required this.last});
  final Family family;
  final FamilyMember m;
  final bool last;

  Future<void> _act(BuildContext context, _MemberAction a) async {
    final app = AppScope.read(context);
    switch (a) {
      case _MemberAction.away || _MemberAction.home:
        await runFamily(context, () => app.familyDo((s) => s.updateMember(m.id, outstation: a == _MemberAction.away)),
            done: a == _MemberAction.away
                ? context.tr('${m.name} is marked as away.', '${m.name} ditanda tiada di rumah.', '已标记${m.name}不在家。')
                : context.tr('${m.name} is marked as home.', '${m.name} ditanda ada di rumah.', '已标记${m.name}在家。'),
            detail: a == _MemberAction.away
                ? context.tr('They are not counted when your family goes to a centre.', 'Mereka tidak dikira apabila keluarga ke pusat.', '家人去中心时不计算他们。')
                : context.tr('They are counted again.', 'Mereka dikira semula.', '他们会再次被计算。'),
            undo: () => app.familyDo((s) => s.updateMember(m.id, outstation: a != _MemberAction.away)));
      case _MemberAction.remove:
        await holdFamily(context, () => app.familyDo((s) => s.removeMember(m.id)),
              done: context.tr('${m.name} will be removed.', '${m.name} akan dibuang.', '将移除${m.name}。'),
              detail: context.tr('They stop seeing locations after the next new invite. Tap Undo to keep them.',
                'Mereka tidak lagi nampak lokasi selepas jemputan baharu. Ketik Batal semula untuk menyimpan mereka.', '下一次新邀请后，他们将无法看到位置。点撤销可保留。'));
      case _MemberAction.leave:
        await holdFamily(context, app.leaveFamily,
              done: context.tr('You will leave the family.', 'Anda akan keluar dari keluarga.', '您将退出家庭。'),
              detail: context.tr('Your location stops being shared. To come back you need a new invite link. Tap Undo to stay.',
                'Lokasi anda berhenti dikongsi. Untuk kembali anda perlukan pautan jemputan baharu. Ketik Batal semula untuk kekal.', '将停止分享您的位置。要重新加入需要新的邀请链接。点撤销可留下。'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final canEdit = family.isAdmin || m.isMe;
    final actions = [
      if (canEdit && !m.outstation) _MemberAction.away,
      if (canEdit && m.outstation) _MemberAction.home,
      if (family.isAdmin && !m.isMe) _MemberAction.remove,
      if (m.isMe) _MemberAction.leave,
    ];
    final details = [
      if (m.isAdmin) context.tr('Admin', 'Admin', '管理员'),
      ageName(context, m.age),
      if (!m.linked) context.tr('No phone app', 'Tiada aplikasi', '没有应用'),
      if (m.mobilityAid) context.tr('Wheelchair', 'Kerusi roda', '轮椅'),
      if (m.outstation) context.tr('Away from home', 'Tiada di rumah', '不在家'),
      if (m.sharing && !m.isMe) context.tr('Sharing location', 'Berkongsi lokasi', '正在分享位置'),
    ];
    return _Row(
      key: ValueKey('member-${m.id}'),
      last: last,
      leading: Text(
        m.name.characters.first.toUpperCase(),
        style: TextStyle(fontWeight: FontWeight.w700, color: context.colors.primary, fontSize: 18),
      ),
      title: m.isMe ? context.tr('${m.name} (you)', '${m.name} (anda)', '${m.name}（您）') : m.name,
      // Only the first word starts with a capital
      subtitle: [details.first, for (final d in details.skip(1)) d.toLowerCase()].join(', '),
      trailing: actions.isEmpty
          ? null
          : PopupMenuButton<_MemberAction>(
              key: ValueKey('member-menu-${m.id}'),
              tooltip: context.tr('Options for ${m.name}', 'Pilihan untuk ${m.name}', '${m.name}的选项'),
              icon: const Icon(Icons.more_vert),
              onSelected: (a) => _act(context, a),
              itemBuilder: (_) => [
                for (final a in actions)
                  PopupMenuItem(
                    key: ValueKey('action-${a.name}'),
                    value: a,
                    child: Text(switch (a) {
                      _MemberAction.away => context.tr('Mark away from home', 'Tanda tiada di rumah', '标记为不在家'),
                      _MemberAction.home => context.tr('Mark back home', 'Tanda sudah di rumah', '标记为在家'),
                      _MemberAction.remove => context.tr('Remove from family', 'Buang dari keluarga', '从家庭移除'),
                      _MemberAction.leave => context.tr('Leave family', 'Keluar keluarga', '退出家庭'),
                    }),
                  ),
              ],
            ),
    );
  }
}

class _LiveLocation extends StatelessWidget {
  const _LiveLocation({required this.family});
  final Family family;

  Future<void> _toggle(BuildContext context) async {
    final app = AppScope.read(context);
    final me = family.me;
    if (!me.sharing) {
      return showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => _ShareSheet(family: family),
      );
    }
    // Undo turns it back on for the time that was left, to the same people
    final until = me.sharingUntil;
    final hours = until == null ? 8 : (until.difference(DateTime.now()).inMinutes / 60).ceil().clamp(1, 24);
    final viewers = [for (final x in family.members) if (x.canSeeMe) x.id];
    await runFamily(
      context,
      () => app.familyDo((s) => s.setSharing(on: false)),
      done: context.tr('Location sharing is off.', 'Perkongsian lokasi dimatikan.', '已停止分享位置。'),
      detail: context.tr('Your family cannot see where you are now.', 'Keluarga anda tidak dapat melihat lokasi anda sekarang.', '家人现在看不到您的位置。'),
      undo: viewers.isEmpty ? null : () => app.familyDo((s) => s.setSharing(on: true, hours: hours, viewerIds: viewers)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final me = family.me;
    final until = me.sharingUntil;
    final toggle = me.outstation ? null : () => _toggle(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(context.tr('Live location', 'Lokasi langsung', '实时位置')),
        GroupCard(
          children: [
            Semantics(
              toggled: me.sharing,
              child: _Row(
                key: const ValueKey('share-location'),
                leading: Icon(Icons.near_me_outlined, color: context.colors.primary),
                title: context.tr('Share my location', 'Kongsi lokasi saya', '分享我的位置'),
                subtitle: me.outstation
                    ? context.tr('Paused because you are marked away from home', 'Dijeda kerana anda ditanda tiada di rumah', '已暂停，因为您被标记为不在家')
                    : me.sharing && until != null
                    ? context.tr(
                        'Until ${clock24(until)}, ${_viewers(context)}. Sent only while the app is open.',
                        'Hingga ${clock24(until)}, ${_viewers(context)}. Dihantar hanya semasa aplikasi dibuka.',
                        '至 ${clock24(until)}，${_viewers(context)}。仅在应用开启时发送。',
                      )
                    : null,
                trailing: ExcludeSemantics(
                  child: Switch(
                    key: const ValueKey('share-switch'),
                    value: me.sharing,
                    onChanged: toggle == null ? null : (_) => toggle(),
                  ),
                ),
                onTap: toggle,
              ),
            ),
            _Row(
              key: const ValueKey('view-map'),
              last: true,
              leading: Icon(Icons.map_outlined, color: context.colors.primary),
              title: context.tr('View family map', 'Lihat peta keluarga', '查看家人地图'),
              trailing: const Chevron(),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FamilyMapScreen())),
            ),
          ],
        ),
      ],
    );
  }

  String _viewers(BuildContext context) {
    final names = [
      for (final m in family.members)
        if (m.canSeeMe) m.name,
    ];
    return context.tr('seen by ${names.join(', ')}', 'dilihat oleh ${names.join(', ')}', '${names.join('、')}可见');
  }
}

/// Chosen viewers and a time limit (Childs et al. 2024, doi:10.1145/3658644.3690342).
class _ShareSheet extends StatefulWidget {
  const _ShareSheet({required this.family});
  final Family family;

  @override
  State<_ShareSheet> createState() => _ShareSheetState();
}

class _ShareSheetState extends State<_ShareSheet> {
  late final Set<String> _who = {for (final m in widget.family.othersWithApp) m.id};
  int _hours = 8;
  bool _busy = false;
  String? _problem;

  Future<void> _start() async {
    final app = AppScope.read(context);
    final nav = Navigator.of(context);
    final host = dialogHost(context);
    setState(() => (_busy = true, _problem = null));
    try {
      await app.familyDo((s) => s.setSharing(on: true, hours: _hours, viewerIds: _who.toList()));
    } catch (_) {
      if (mounted) setState(() => (_busy = false, _problem = app.familyError ?? 'Something went wrong. Try again.'));
      return;
    }
    if (!mounted) return;
    nav.pop();
    await runFamily(
      // ignore: use_build_context_synchronously
      host,
      () async {},
      done: context.tr('Location sharing is on.', 'Perkongsian lokasi dihidupkan.', '已开始分享位置。'),
      detail: context.tr('${_who.length} ${_who.length == 1 ? 'person' : 'people'} can see you for $_hours ${_hours == 1 ? 'hour' : 'hours'}.',
          '${_who.length} orang boleh melihat anda selama $_hours jam.', '${_who.length} 人可在 $_hours 小时内看到您。'),
      undo: () => app.familyDo((s) => s.setSharing(on: false)),
    );
  }

  @override
  Widget build(BuildContext context) {
    final others = widget.family.othersWithApp;
    return Padding(
      padding: const EdgeInsets.fromLTRB(kMargin, 0, kMargin, 16),
      child: SingleChildScrollView(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(context.tr('Who can see your location?', 'Siapa boleh lihat lokasi anda?', '谁可以看到您的位置？'), style: context.text.titleLarge),
            if (others.isEmpty)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 12),
                child: Text(
                  context.tr(
                    'Nobody else in the family has the app yet. Send them the invite link first.',
                    'Belum ada ahli keluarga lain yang ada aplikasi. Hantar pautan jemputan dahulu.',
                    '家里还没有其他人安装应用。请先发送邀请链接。',
                  ),
                  key: const ValueKey('share-nobody'),
                  style: context.text.bodyLarge,
                ),
              ),
            for (final m in others)
              CheckboxListTile(
                key: ValueKey('viewer-${m.id}'),
                contentPadding: EdgeInsets.zero,
                value: _who.contains(m.id),
                title: Text(m.name),
                onChanged: (v) => setState(() => v == true ? _who.add(m.id) : _who.remove(m.id)),
              ),
            const SizedBox(height: kGap),
            Text(context.tr('For how long?', 'Berapa lama?', '分享多久？'), style: context.text.labelMedium),
            const SizedBox(height: 8),
            ChoiceBoxes<int>(
              keyPrefix: 'hours',
              values: FamilyService.shareHours,
              selected: {_hours},
              label: (h) => context.tr('$h ${h == 1 ? 'hour' : 'hours'}', '$h jam', '$h 小时'),
              onTap: (h) => setState(() => _hours = h),
            ),
            if (_problem != null) _SheetProblem(_problem!),
            const SizedBox(height: 16),
            FilledButton(
              key: const ValueKey('share-start'),
              onPressed: _who.isEmpty || _busy ? null : _start,
              child: Text(context.tr('Start sharing', 'Mula berkongsi', '开始分享')),
            ),
          ],
        ),
      ),
    );
  }
}

enum _CentreAction { change, another, cancel }

class _Shelter extends StatelessWidget {
  const _Shelter({required this.family});
  final Family family;

  Future<void> _act(BuildContext context, _CentreAction a) async {
    final app = AppScope.read(context);
    switch (a) {
      case _CentreAction.change:
        await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FamilyCheckInScreen()));
      case _CentreAction.another:
        final before = family.checkIn;
        final done = context.tr('Checked again from where you are now.', 'Disemak semula dari lokasi anda sekarang.', '已按您目前的位置重新安排。');
        if (!await runFamily(context, app.reassignFamily) || !context.mounted) return;
        final now = app.family?.checkIn?.centreName;
        // Undo asks for the old centre again; it fails kindly if its places are gone
        await runFamily(context, () async {},
            done: done,
            detail: now == null ? null : context.tr('Go to $now.', 'Pergi ke $now.', '请前往$now。'),
            undo: before?.centreId == null
                ? null
                : () => app
                    .registerFamily(
                        memberIds: before!.memberIds.toList(),
                        extraPeople: before.extraPeople,
                        pets: before.pets,
                        centreId: before.centreId,
                        replaceOther: true)
                    .then((_) {}));
      case _CentreAction.cancel:
        await holdFamily(context, app.cancelFamilyCheckIn,
            done: context.tr('Your places will be given back.', 'Tempat anda akan dilepaskan.', '您的位置将被释放。'),
            detail: context.tr('Tap Undo to keep them.', 'Ketik Batal semula untuk menyimpannya.', '点撤销可保留。'));
    }
  }

  @override
  Widget build(BuildContext context) {
    final app = AppScope.of(context);
    final ci = family.checkIn;
    final centre = ci == null ? null : app.centres.where((x) => x.point.id == ci.centreId).firstOrNull;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        SectionHeader(context.tr('Relief centre', 'Pusat pemindahan', '疏散中心')),
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: kMargin),
          child: AppCard(
            key: const ValueKey('family-shelter'),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (ci == null) ...[
                  Text(
                    context.tr(
                      'The app finds one centre with room for everyone, so your family stays together.',
                      'Aplikasi mencari satu pusat yang muat semua, supaya keluarga anda kekal bersama.',
                      '应用会找一个能容纳所有人的中心，让全家在一起。',
                    ),
                    style: context.text.bodyLarge,
                  ),
                  const SizedBox(height: 16),
                  FilledButton.icon(
                    key: const ValueKey('family-find-centre'),
                    onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FamilyCheckInScreen())),
                    icon: const Icon(Icons.home_work_outlined),
                    label: Text(context.tr('Find a centre for our family', 'Cari pusat untuk keluarga kami', '为全家找中心')),
                  ),
                ] else ...[
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              ci.centreName ?? context.tr('No centre with room yet', 'Belum ada pusat yang muat', '暂无有空位的中心'),
                              key: const ValueKey('family-centre-name'),
                              style: context.text.titleLarge,
                            ),
                            const SizedBox(height: 2),
                            Text(
                              [
                                ci.arrived
                                    ? context.tr('Checked in by staff', 'Didaftar masuk oleh petugas', '已由工作人员登记入住')
                                    : context.tr('On the way', 'Dalam perjalanan', '在路上'),
                                context.tr('${ci.total} ${ci.total == 1 ? 'person' : 'people'}', '${ci.total} orang', '${ci.total} 人'),
                                if (ci.registeredBy != null && !ci.registeredByMe)
                                  context.tr('by ${ci.registeredBy}', 'oleh ${ci.registeredBy}', '由${ci.registeredBy}登记'),
                              ].join(', '),
                              style: context.text.bodyLarge!.copyWith(color: context.colors.textMuted),
                            ),
                          ],
                        ),
                      ),
                      if (!ci.arrived)
                        PopupMenuButton<_CentreAction>(
                          key: const ValueKey('family-menu'),
                          tooltip: context.tr('Change or cancel', 'Tukar atau batal', '更改或取消'),
                          icon: const Icon(Icons.more_vert),
                          onSelected: (a) => _act(context, a),
                          itemBuilder: (_) => [
                            PopupMenuItem(
                              key: const ValueKey('family-change'),
                              value: _CentreAction.change,
                              child: Text(context.tr('Change who is coming or the centre', 'Tukar siapa datang atau pusat', '更改前往人员或中心')),
                            ),
                            PopupMenuItem(
                              key: const ValueKey('family-reassign'),
                              value: _CentreAction.another,
                              child: Text(context.tr('Find another centre from here', 'Cari pusat lain dari sini', '从这里找其他中心')),
                            ),
                            PopupMenuItem(
                              key: const ValueKey('family-cancel'),
                              value: _CentreAction.cancel,
                              child: Text(context.tr("We're not coming", 'Kami tidak datang', '我们不去了')),
                            ),
                          ],
                        ),
                    ],
                  ),
                  if (ci.note != null && ci.note!.isNotEmpty) ...[
                    const SizedBox(height: 8),
                    Text(ci.note!, key: const ValueKey('family-note'), style: context.text.bodyMedium),
                  ],
                  if (!ci.arrived && centre != null) ...[
                    const SizedBox(height: 16),
                    FilledButton.icon(
                      key: const ValueKey('family-directions'),
                      onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => RouteScreen(centre: centre.point))),
                      icon: const Icon(Icons.directions),
                      label: Text(context.tr('Show route', 'Tunjuk laluan', '显示路线')),
                    ),
                  ],
                ],
              ],
            ),
          ),
        ),
      ],
    );
  }
}
