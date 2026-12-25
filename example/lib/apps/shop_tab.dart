import 'dart:async';
import 'dart:convert';

// ignore: deprecated_member_use
import 'package:flutter/material.dart';
import 'package:logspy/logspy.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../client.dart';
import '../demo_targets.dart';
import '../theme.dart';

class ShopProduct {
  const ShopProduct({
    required this.id,
    required this.name,
    required this.subtitle,
    required this.price,
    required this.imageUrl,
    required this.icon,
    required this.tint,
  });

  final String id;
  final String name;
  final String subtitle;
  final int price;
  final String imageUrl;
  final IconData icon;
  final Color tint;
}

const List<ShopProduct> kShopProducts = <ShopProduct>[
  ShopProduct(
    id: 'sku-hoodie',
    name: 'LOGSPY Hoodie',
    subtitle: 'Heavyweight fleece · Violet crest',
    price: 64,
    imageUrl: 'https://picsum.photos/seed/logspy-hoodie/240/240',
    icon: Icons.checkroom_rounded,
    tint: AppPalette.violetSoft,
  ),
  ShopProduct(
    id: 'sku-keycaps',
    name: 'Violet Keycaps',
    subtitle: 'PBT double-shot · Dark slate',
    price: 48,
    imageUrl: 'https://picsum.photos/seed/logspy-keys/240/240',
    icon: Icons.keyboard_alt_outlined,
    tint: AppPalette.sky,
  ),
  ShopProduct(
    id: 'sku-cable',
    name: 'Braided USB-C',
    subtitle: '2 m · High-speed data',
    price: 19,
    imageUrl: 'https://picsum.photos/seed/logspy-usb/240/240',
    icon: Icons.cable_rounded,
    tint: AppPalette.green,
  ),
  ShopProduct(
    id: 'sku-stickers',
    name: 'Sticker Pack',
    subtitle: '8 matte vinyl die-cut decals',
    price: 9,
    imageUrl: 'https://picsum.photos/seed/logspy-stickers/240/240',
    icon: Icons.auto_awesome_outlined,
    tint: AppPalette.amber,
  ),
];

/// The cart, kept outside the tab so it survives a tab switch and the panel's
/// actions can change it from any screen.
class ShopCart extends ChangeNotifier {
  final Map<String, int> _items = <String, int>{'sku-hoodie': 1};

  int quantity(String id) => _items[id] ?? 0;

  int get count => _items.values.fold(0, (sum, n) => sum + n);

  int get total {
    var sum = 0;
    for (final p in kShopProducts) {
      sum += quantity(p.id) * p.price;
    }
    return sum;
  }

  /// Adds or removes [delta] of [product] and logs the cart.
  void update(ShopProduct product, int delta) {
    final next = quantity(product.id) + delta;
    if (next <= 0) {
      _items.remove(product.id);
    } else {
      _items[product.id] = next;
    }
    LogSpy.log(
      'Cart updated',
      level: LogSpyLevel.info,
      data: <String, Object?>{
        'action': delta > 0 ? 'add' : 'remove',
        'product': product.id,
        'items': [
          for (final p in kShopProducts)
            if (quantity(p.id) > 0)
              <String, Object?>{'sku': p.id, 'name': p.name, 'qty': quantity(p.id)},
        ],
        'total': total,
      },
    );
    _changed();
  }

  void clear() {
    _items.clear();
    _changed();
  }

  void _changed() {
    notifyListeners();
    unawaited(_persist());
  }

  Future<void> _persist() async {
    try {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setInt('shop_cart_items', count);
      await prefs.setInt('shop_cart_total', total);
    } catch (_) {
      // Safe fallback in unit environments without SharedPreferences channel.
    }
  }
}

final ShopCart shopCart = ShopCart();

class ShopTab extends StatefulWidget {
  const ShopTab({super.key});

  @override
  State<ShopTab> createState() => _ShopTabState();
}

class _ShopTabState extends State<ShopTab> {
  final ScrollController _scrollController = ScrollController();
  bool _checkingOut = false;
  bool _checkingPromo = false;
  String? _promoMessage;

  int get _itemCount => shopCart.count;

  int get _totalDollars => shopCart.total;

  @override
  void initState() {
    super.initState();
    shopCart.addListener(_onCartChanged);
  }

  @override
  void dispose() {
    _scrollController.dispose();
    shopCart.removeListener(_onCartChanged);
    super.dispose();
  }

  void _onCartChanged() => setState(() {});

  void _updateQty(ShopProduct product, int delta) => shopCart.update(product, delta);

  Future<void> _applyBadPromo() async {
    if (_checkingPromo) return;
    setState(() {
      _checkingPromo = true;
      _promoMessage = null;
    });
    try {
      await dio.get<Object?>('/does-not-exist');
    } on Exception catch (_) {
      talker.warning('Promo code TRY404 invalid (404)');
      if (mounted) {
        setState(() => _promoMessage = 'Promo TRY404 returned 404 (logged to Network & Talker)');
      }
    } finally {
      if (mounted) setState(() => _checkingPromo = false);
    }
  }

  Future<void> _checkout() async {
    if (_checkingOut || _itemCount == 0) return;
    setState(() => _checkingOut = true);
    try {
      final count = _itemCount;
      final total = _totalDollars;
      await client.post(
        Uri.parse('https://jsonplaceholder.typicode.com/posts'),
        headers: const <String, String>{
          'content-type': 'application/json',
          'authorization': 'Bearer secret',
        },
        body: jsonEncode(<String, Object?>{'items': count, 'total': total}),
      );
      if (!mounted) return;
      setState(() => _promoMessage = null);
      shopCart.clear();
      unawaited(
        showStyledDialog(
          context,
          title: 'Order confirmed',
          message: 'POST /posts returned 201 Created. Check Network for the redacted auth header.',
          icon: Icons.check_circle_outline_rounded,
          iconColor: AppPalette.green,
        ),
      );
    } finally {
      if (mounted) setState(() => _checkingOut = false);
    }
  }

  // Uncaught on purpose, thrown from the app's own code so the stack names it.
  void _simulateCrash() => scheduleMicrotask(_openPaymentSheet);

  void _openPaymentSheet() => throw StateError('Payment sheet failed to initialize (demo)');

  @override
  Widget build(BuildContext context) {
    final rid = roomShortId();
    return ListView(
      controller: _scrollController,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 92),
      children: [
        AppHeaderRow(title: 'LOGSPY Shop', subtitle: deviceSubtitle('Mini store demo')),
        const SizedBox(height: 14),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.border),
          ),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      rid == null
                          ? 'Cart · ${_itemCount == 1 ? '1 item' : '$_itemCount items'}'
                          : 'Room $rid · $_itemCount in cart',
                      style: const TextStyle(
                        color: AppPalette.fg,
                        fontSize: 14,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 3),
                    const Text(
                      'Tap products or checkout to watch Console, Network, Routes & Storage.',
                      style: TextStyle(color: AppPalette.muted, fontSize: 12),
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              TapBadge(
                key: DemoTargets.key('shop.cart_badge'),
                text: '\$$_totalDollars',
                tint: AppPalette.violetSoft,
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        const SectionLabel('Catalog'),
        const SizedBox(height: 8),
        for (final product in kShopProducts) ...[
          _ProductCard(
            cardKey: product.id == 'sku-hoodie' ? DemoTargets.key('shop.hoodie_card') : null,
            addKey:
                product.id == 'sku-hoodie'
                    ? DemoTargets.key('shop.hoodie_add')
                    : product.id == 'sku-keycaps'
                    ? DemoTargets.key('shop.keycaps_add')
                    : null,
            product: product,
            qty: shopCart.quantity(product.id),
            onOpen: () async {
              final added = await Navigator.of(context).pushNamed('/product', arguments: product);
              if (added == true && mounted) {
                _updateQty(product, 1);
              }
            },
            onAdd: () => _updateQty(product, 1),
            onRemove: () => _updateQty(product, -1),
          ),
          const SizedBox(height: 10),
        ],
        const SizedBox(height: 6),
        const SectionLabel('Checkout & error triggers'),
        const SizedBox(height: 8),
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            color: AppPalette.card,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppPalette.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: AppPalette.amber,
                        side: BorderSide(color: AppPalette.amber.withValues(alpha: 0.4)),
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: _checkingPromo ? null : () => unawaited(_applyBadPromo()),
                      icon:
                          _checkingPromo
                              ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: AppPalette.amber,
                                ),
                              )
                              : const Icon(Icons.local_offer_outlined, size: 17),
                      label: const Text('Promo 404'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: FilledButton.icon(
                      key: DemoTargets.key('shop.checkout'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppPalette.violet,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed:
                          _checkingOut || _itemCount == 0 ? null : () => unawaited(_checkout()),
                      icon:
                          _checkingOut
                              ? const SizedBox(
                                width: 14,
                                height: 14,
                                child: CircularProgressIndicator(
                                  strokeWidth: 2,
                                  color: Colors.white,
                                ),
                              )
                              : const Icon(Icons.shopping_bag_outlined, size: 17),
                      label: Text('Checkout \$$_totalDollars'),
                    ),
                  ),
                ],
              ),
              if (_promoMessage != null) ...[
                const SizedBox(height: 10),
                Text(_promoMessage!, style: const TextStyle(color: AppPalette.amber, fontSize: 12)),
              ],
              const SizedBox(height: 10),
              TextButton.icon(
                key: DemoTargets.key('shop.crash'),
                style: TextButton.styleFrom(
                  foregroundColor: AppPalette.red,
                  minimumSize: const Size.fromHeight(40),
                ),
                onPressed: _simulateCrash,
                icon: const Icon(Icons.error_outline_rounded, size: 17),
                label: const Text('Simulate checkout crash'),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ProductCard extends StatelessWidget {
  const _ProductCard({
    this.cardKey,
    this.addKey,
    required this.product,
    required this.qty,
    required this.onOpen,
    required this.onAdd,
    required this.onRemove,
  });

  final GlobalKey? cardKey;
  final GlobalKey? addKey;
  final ShopProduct product;
  final int qty;
  final VoidCallback onOpen;
  final VoidCallback onAdd;
  final VoidCallback onRemove;

  @override
  Widget build(BuildContext context) {
    return Container(
      key: cardKey,
      decoration: BoxDecoration(
        color: AppPalette.card,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppPalette.border),
      ),
      clipBehavior: Clip.antiAlias,
      child: Material(
        color: Colors.transparent,
        child: InkWell(
          onTap: onOpen,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Row(
              children: [
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: product.tint.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                    border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
                  ),
                  clipBehavior: Clip.antiAlias,
                  child: _ProductImage(product: product, iconSize: 24),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        product.name,
                        style: const TextStyle(
                          color: AppPalette.fg,
                          fontSize: 14,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 2),
                      Text(
                        product.subtitle,
                        style: const TextStyle(color: AppPalette.muted, fontSize: 12),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '\$${product.price}',
                        style: const TextStyle(
                          color: AppPalette.violetSoft,
                          fontSize: 13,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                if (qty > 0)
                  Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      _MiniIconButton(icon: Icons.remove_rounded, onTap: onRemove),
                      Padding(
                        padding: const EdgeInsets.symmetric(horizontal: 8),
                        child: Text(
                          '$qty',
                          style: const TextStyle(
                            color: AppPalette.fg,
                            fontSize: 13,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      _MiniIconButton(
                        key: addKey,
                        icon: Icons.add_rounded,
                        onTap: onAdd,
                        filled: true,
                      ),
                    ],
                  )
                else
                  OutlinedButton(
                    key: addKey,
                    style: OutlinedButton.styleFrom(
                      foregroundColor: AppPalette.violetSoft,
                      side: BorderSide(color: AppPalette.violet.withValues(alpha: 0.4)),
                      minimumSize: const Size(64, 36),
                      padding: const EdgeInsets.symmetric(horizontal: 12),
                      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    ),
                    onPressed: onAdd,
                    child: const Text('Add'),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ProductImage extends StatelessWidget {
  const _ProductImage({required this.product, required this.iconSize, this.showErrorLabel = false});

  final ShopProduct product;
  final double iconSize;
  final bool showErrorLabel;

  Widget _loading() => ColoredBox(
    color: product.tint.withValues(alpha: 0.12),
    child: Center(
      child: Stack(
        alignment: Alignment.center,
        children: [
          Icon(product.icon, color: product.tint.withValues(alpha: 0.55), size: iconSize),
          SizedBox(
            width: iconSize + 12,
            height: iconSize + 12,
            child: CircularProgressIndicator(
              strokeWidth: 2,
              color: product.tint.withValues(alpha: 0.8),
            ),
          ),
        ],
      ),
    ),
  );

  Widget _error() => ColoredBox(
    color: AppPalette.raised,
    child: Center(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(Icons.broken_image_outlined, color: AppPalette.muted, size: iconSize * 0.8),
          if (showErrorLabel) ...[
            const SizedBox(height: 6),
            const Text(
              'Image unavailable',
              style: TextStyle(color: AppPalette.muted, fontSize: 12),
            ),
          ],
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Image.network(
      product.imageUrl,
      fit: BoxFit.cover,
      frameBuilder: (context, child, frame, wasSynchronouslyLoaded) {
        if (wasSynchronouslyLoaded || frame != null) return child;
        return _loading();
      },
      loadingBuilder: (context, child, progress) {
        if (progress == null) return child;
        return _loading();
      },
      errorBuilder: (_, _, _) => _error(),
    );
  }
}

class _MiniIconButton extends StatelessWidget {
  const _MiniIconButton({super.key, required this.icon, required this.onTap, this.filled = false});

  final IconData icon;
  final VoidCallback onTap;
  final bool filled;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: filled ? AppPalette.violet : AppPalette.raised,
      borderRadius: BorderRadius.circular(8),
      child: InkWell(
        borderRadius: BorderRadius.circular(8),
        onTap: onTap,
        child: SizedBox(
          width: 32,
          height: 32,
          child: Icon(icon, size: 16, color: filled ? Colors.white : AppPalette.fg),
        ),
      ),
    );
  }
}

class ProductDetailPage extends StatelessWidget {
  const ProductDetailPage({super.key, required this.product});

  final ShopProduct product;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(
          key: DemoTargets.key('product.back'),
          icon: const Icon(Icons.arrow_back_rounded),
          tooltip: 'Back',
          onPressed: () => Navigator.of(context).pop(),
        ),
        title: Text(product.name),
      ),
      body: Padding(
        padding: const EdgeInsets.all(20),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Container(
              height: 180,
              decoration: BoxDecoration(
                color: AppPalette.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
              ),
              clipBehavior: Clip.antiAlias,
              child: _ProductImage(product: product, iconSize: 42, showErrorLabel: true),
            ),
            const SizedBox(height: 16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(
                color: AppPalette.card,
                borderRadius: BorderRadius.circular(16),
                border: Border.all(color: AppPalette.border),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const TagChip('ROUTE /product', color: AppPalette.violetSoft),
                      const Spacer(),
                      Text(
                        '\$${product.price}',
                        style: const TextStyle(
                          color: AppPalette.violetSoft,
                          fontSize: 18,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 10),
                  Text(
                    product.name,
                    style: const TextStyle(
                      color: AppPalette.fg,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    '${product.subtitle}. Pushing this screen was recorded in the Routes tab.',
                    style: const TextStyle(color: AppPalette.muted, fontSize: 13),
                  ),
                  const SizedBox(height: 16),
                  SizedBox(
                    width: double.infinity,
                    child: FilledButton.icon(
                      key: DemoTargets.key('product.add'),
                      style: FilledButton.styleFrom(
                        backgroundColor: AppPalette.violet,
                        foregroundColor: Colors.white,
                        minimumSize: const Size.fromHeight(44),
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      onPressed: () => Navigator.of(context).pop(true),
                      icon: const Icon(Icons.add_shopping_cart_rounded, size: 18),
                      label: const Text('Add to cart'),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
