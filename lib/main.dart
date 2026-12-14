import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/gestures.dart';
import 'package:http/http.dart' as http;

void main() {
  runApp(const ProductsApp());
}

const mainColor = Color(0xFF722F45);
const backgroundColor = Color(0xFFFAF3E9);
const fieldColor = Color(0xFFFFFDF9);
const lineColor = Color(0xFFDCCABB);
final corners = BorderRadius.circular(20);

double readNumber(dynamic value) {
  if (value is! num || !value.isFinite) {
    throw const FormatException('Сервер вернул некорректные данные');
  }
  return value.toDouble();
}

class Product {
  final int id;
  final String title;
  final String description;
  final String category;
  final double price;
  final double? rating;
  final String image;

  Product(
    this.id,
    this.title,
    this.description,
    this.category,
    this.price,
    this.rating,
    this.image,
  );

  factory Product.fromJson(Map<String, dynamic> data) {
    final id = data['id'];
    final title = data['title'];
    final description = data['description'];
    final category = data['category'];
    final image = data['thumbnail'];
    final price = readNumber(data['price']);
    final rating = data['rating'] == null ? null : readNumber(data['rating']);
    if (id is! int ||
        id <= 0 ||
        title is! String ||
        title.trim().isEmpty ||
        description is! String ||
        category is! String ||
        category.trim().isEmpty ||
        image is! String ||
        price < 0 ||
        (rating != null && (rating < 0 || rating > 5))) {
      throw const FormatException('Сервер вернул некорректный продукт');
    }
    return Product(id, title, description, category, price, rating, image);
  }
}

// Адрес API и запрос находятся отдельно от экрана.
class ProductApiClient {
  final http.Client client;

  ProductApiClient(this.client);

  Future<Map<String, dynamic>> getProducts() async {
    final url = Uri.https('dummyjson.com', '/products', {
      'limit': '0',
      'select': 'id,title,description,price,rating,category,thumbnail',
    });
    final response = await client.get(url).timeout(const Duration(seconds: 15));
    if (response.statusCode == 404) {
      throw const FormatException(
        'Каталог не найден (404). Попробуйте ещё раз.',
      );
    }
    if (response.statusCode == 429) {
      throw const FormatException('Слишком много запросов. Попробуйте позже.');
    }
    if (response.statusCode != 200) {
      throw FormatException(
        'Ошибка сервера (${response.statusCode}). Попробуйте ещё раз.',
      );
    }
    dynamic data;
    try {
      data = jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      throw const FormatException('Сервер вернул некорректные данные');
    }
    if (data is! Map<String, dynamic>) {
      throw const FormatException('Сервер вернул некорректные данные');
    }
    return data;
  }

  void close() {
    client.close();
  }
}

class ProductRepository {
  final ProductApiClient api;

  ProductRepository(this.api);

  Future<List<Product>> load() async {
    final data = await api.getProducts();
    final items = data['products'];
    if (items is! List) {
      throw const FormatException('Сервер не вернул список продуктов');
    }
    final List<Product> products = [];
    final Set<int> ids = {};
    for (final item in items) {
      if (item is! Map<String, dynamic>) {
        throw const FormatException('Сервер вернул некорректный продукт');
      }
      final product = Product.fromJson(item);
      if (!ids.add(product.id)) {
        throw const FormatException('Сервер вернул повторяющиеся продукты');
      }
      products.add(product);
    }
    return products;
  }
}

Widget productImage(Product product, double width, double height) {
  return Image.network(
    product.image,
    width: width,
    height: height,
    fit: BoxFit.contain,
    loadingBuilder: (context, child, progress) {
      if (progress == null) return child;
      return SizedBox(
        width: width,
        height: height,
        child: const Center(
          child: SizedBox(
            width: 24,
            height: 24,
            child: CircularProgressIndicator(strokeWidth: 2, color: mainColor),
          ),
        ),
      );
    },
    errorBuilder: (context, error, stackTrace) => SizedBox(
      width: width,
      height: height,
      child: const Icon(
        Icons.broken_image_outlined,
        color: Color(0xFF7D6266),
        size: 36,
      ),
    ),
  );
}

class ProductsApp extends StatelessWidget {
  final http.Client? client;

  const ProductsApp({super.key, this.client});

  @override
  Widget build(BuildContext context) {
    final border = OutlineInputBorder(
      borderRadius: corners,
      borderSide: const BorderSide(color: lineColor),
    );
    return MaterialApp(
      title: 'Справочник продуктов',
      debugShowCheckedModeBanner: false,
      theme: ThemeData(
        colorScheme: ColorScheme.fromSeed(seedColor: mainColor),
        scaffoldBackgroundColor: backgroundColor,
        appBarTheme: const AppBarTheme(
          backgroundColor: backgroundColor,
          foregroundColor: mainColor,
        ),
        inputDecorationTheme: InputDecorationTheme(
          filled: true,
          fillColor: fieldColor,
          border: border,
          enabledBorder: border,
          focusedBorder: border.copyWith(
            borderSide: const BorderSide(color: mainColor, width: 1.5),
          ),
          contentPadding: const EdgeInsets.symmetric(
            horizontal: 16,
            vertical: 16,
          ),
        ),
        filledButtonTheme: FilledButtonThemeData(
          style: FilledButton.styleFrom(
            backgroundColor: mainColor,
            foregroundColor: Colors.white,
            minimumSize: const Size.fromHeight(50),
            shape: RoundedRectangleBorder(borderRadius: corners),
          ),
        ),
      ),
      home: ProductListScreen(client: client),
    );
  }
}

class ProductListScreen extends StatefulWidget {
  final http.Client? client;

  const ProductListScreen({super.key, this.client});

  @override
  State<ProductListScreen> createState() => ProductState();
}

class ProductState extends State<ProductListScreen> {
  late final ProductRepository repository;
  final categoryController = ScrollController();
  List<Product> products = [];
  final Set<int> favorites = {};
  String query = '';
  String? category;
  String sort = 'default';
  bool onlyFavorites = false;
  bool loading = false;
  String error = '';

  @override
  void initState() {
    super.initState();
    repository = ProductRepository(
      ProductApiClient(widget.client ?? http.Client()),
    );
    loadProducts();
  }

  @override
  void dispose() {
    categoryController.dispose();
    repository.api.close();
    super.dispose();
  }

  Future<void> loadProducts() async {
    if (loading) return;
    setState(() {
      loading = true;
      error = '';
    });
    try {
      final result = await repository.load();
      if (!mounted) return;
      setState(() {
        products = result;
        if (category != null &&
            !products.any((item) => item.category == category)) {
          category = null;
        }
      });
    } on TimeoutException {
      if (mounted)
        setState(() => error = 'Сервер не ответил. Попробуйте ещё раз.');
    } on http.ClientException {
      if (mounted)
        setState(() => error = 'Нет связи с сервером. Проверьте интернет.');
    } on FormatException catch (e) {
      if (mounted) setState(() => error = e.message);
    } catch (_) {
      if (mounted)
        setState(
          () => error = 'Не удалось загрузить продукты. Попробуйте ещё раз.',
        );
    } finally {
      if (mounted) setState(() => loading = false);
    }
  }

  List<String> getCategories() {
    final Set<String> names = {};
    for (final product in products) {
      names.add(product.category);
    }
    final result = names.toList();
    result.sort();
    return result;
  }

  List<Product> getShownProducts() {
    final name = query.trim().toLowerCase();
    final List<Product> result = [];
    for (final product in products) {
      if (!product.title.toLowerCase().contains(name)) continue;
      if (category != null && product.category != category) continue;
      if (onlyFavorites && !favorites.contains(product.id)) continue;
      result.add(product);
    }
    if (sort == 'cheap') {
      result.sort((a, b) => a.price.compareTo(b.price));
    }
    if (sort == 'expensive') {
      result.sort((a, b) => b.price.compareTo(a.price));
    }
    return result;
  }

  void toggleFavorite(Product product) {
    setState(() {
      if (favorites.contains(product.id)) {
        favorites.remove(product.id);
      } else {
        favorites.add(product.id);
      }
    });
  }

  void scrollCategories(int direction) {
    if (!categoryController.hasClients) return;
    final step = categoryController.position.viewportDimension * 0.8;
    final position = (categoryController.offset + step * direction)
        .clamp(0.0, categoryController.position.maxScrollExtent)
        .toDouble();
    categoryController.animateTo(
      position,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  Widget header() {
    final categories = getCategories();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'Справочник продуктов',
          style: TextStyle(fontSize: 26, fontWeight: FontWeight.w600),
        ),
        const SizedBox(height: 18),
        TextField(
          textInputAction: TextInputAction.search,
          decoration: const InputDecoration(
            labelText: 'Поиск',
            hintText: 'Название продукта',
            prefixIcon: Icon(Icons.search_rounded),
          ),
          onChanged: (value) => setState(() => query = value),
          onSubmitted: (_) => FocusScope.of(context).unfocus(),
        ),
        const SizedBox(height: 12),
        Row(
          children: [
            IconButton(
              tooltip: 'Категории влево',
              onPressed: () => scrollCategories(-1),
              icon: const Icon(Icons.chevron_left_rounded),
              color: mainColor,
            ),
            Expanded(
              child: ScrollConfiguration(
                behavior: ScrollConfiguration.of(context).copyWith(
                  dragDevices: {
                    ...ScrollConfiguration.of(context).dragDevices,
                    PointerDeviceKind.mouse,
                  },
                ),
                child: SingleChildScrollView(
                  controller: categoryController,
                  scrollDirection: Axis.horizontal,
                  child: Row(
                    children: [
                      ChoiceChip(
                        label: const Text('Все'),
                        selected: category == null,
                        onSelected: (_) => setState(() => category = null),
                      ),
                      for (final name in categories)
                        Padding(
                          padding: const EdgeInsets.only(left: 8),
                          child: ChoiceChip(
                            label: Text(name.replaceAll('-', ' ')),
                            selected: category == name,
                            onSelected: (_) => setState(() => category = name),
                          ),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            IconButton(
              tooltip: 'Категории вправо',
              onPressed: () => scrollCategories(1),
              icon: const Icon(Icons.chevron_right_rounded),
              color: mainColor,
            ),
          ],
        ),
        const SizedBox(height: 12),
        DropdownButtonFormField<String>(
          initialValue: sort,
          isExpanded: true,
          decoration: const InputDecoration(labelText: 'Сортировка'),
          items: const [
            DropdownMenuItem(value: 'default', child: Text('Без сортировки')),
            DropdownMenuItem(value: 'cheap', child: Text('Сначала дешевле')),
            DropdownMenuItem(value: 'expensive', child: Text('Сначала дороже')),
          ],
          onChanged: (value) {
            if (value != null) setState(() => sort = value);
          },
        ),
        const SizedBox(height: 10),
        FilterChip(
          label: const Text('Избранное'),
          avatar: const Icon(Icons.star_rounded, size: 18),
          selected: onlyFavorites,
          onSelected: (value) => setState(() => onlyFavorites = value),
        ),
      ],
    );
  }

  Widget productCard(Product product) {
    return Card(
      margin: EdgeInsets.zero,
      elevation: 0,
      color: fieldColor,
      clipBehavior: Clip.antiAlias,
      shape: RoundedRectangleBorder(
        borderRadius: corners,
        side: const BorderSide(color: lineColor),
      ),
      child: InkWell(
        onTap: () => Navigator.push(
          context,
          MaterialPageRoute(
            builder: (_) => ProductDetailScreen(product: product),
          ),
        ),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Row(
            children: [
              ClipRRect(
                borderRadius: corners,
                child: productImage(product, 80, 90),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Text(
                            product.title,
                            maxLines: 3,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              fontSize: 17,
                              fontWeight: FontWeight.w600,
                            ),
                          ),
                        ),
                        IconButton(
                          key: ValueKey('favorite_${product.id}'),
                          tooltip: favorites.contains(product.id)
                              ? 'Убрать из избранного'
                              : 'Добавить в избранное',
                          onPressed: () => toggleFavorite(product),
                          icon: Icon(
                            favorites.contains(product.id)
                                ? Icons.star_rounded
                                : Icons.star_border_rounded,
                          ),
                          color: mainColor,
                        ),
                      ],
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Цена: ${product.price.toStringAsFixed(2)}',
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w600,
                        color: mainColor,
                      ),
                    ),
                    if (product.rating != null) ...[
                      const SizedBox(height: 6),
                      Row(
                        children: [
                          const Icon(
                            Icons.star_rounded,
                            color: mainColor,
                            size: 18,
                          ),
                          Text(
                            ' ${product.rating!.toStringAsFixed(1)}',
                            style: const TextStyle(fontSize: 14),
                          ),
                        ],
                      ),
                    ],
                  ],
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final shown = getShownProducts();
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 480),
            child: CustomScrollView(
              slivers: [
                SliverPadding(
                  padding: const EdgeInsets.fromLTRB(20, 20, 20, 0),
                  sliver: SliverToBoxAdapter(child: header()),
                ),
                if (loading)
                  const SliverToBoxAdapter(
                    child: Padding(
                      padding: EdgeInsets.all(36),
                      child: Center(
                        child: CircularProgressIndicator(color: mainColor),
                      ),
                    ),
                  )
                else if (error.isNotEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            error,
                            style: const TextStyle(
                              color: mainColor,
                              fontSize: 16,
                            ),
                          ),
                          const SizedBox(height: 12),
                          FilledButton(
                            onPressed: loadProducts,
                            child: const Text('Повторить'),
                          ),
                        ],
                      ),
                    ),
                  )
                else if (shown.isEmpty)
                  SliverToBoxAdapter(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Text(
                        onlyFavorites && favorites.isEmpty
                            ? 'В избранном пока нет продуктов.'
                            : 'Продукты не найдены. Попробуйте изменить поиск или категорию.',
                        style: const TextStyle(
                          fontSize: 16,
                          color: Color(0xFF7D6266),
                        ),
                      ),
                    ),
                  )
                else
                  SliverPadding(
                    padding: const EdgeInsets.fromLTRB(20, 16, 20, 20),
                    sliver: SliverList.builder(
                      itemCount: shown.length,
                      itemBuilder: (context, index) => Padding(
                        key: ValueKey(shown[index].id),
                        padding: const EdgeInsets.only(bottom: 12),
                        child: productCard(shown[index]),
                      ),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class ProductDetailScreen extends StatelessWidget {
  final Product product;

  const ProductDetailScreen({super.key, required this.product});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: backgroundColor,
      alignment: Alignment.center,
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 480),
        child: Scaffold(
          appBar: AppBar(),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      color: fieldColor,
                      borderRadius: corners,
                      border: Border.all(color: lineColor),
                    ),
                    child: productImage(product, double.infinity, 220),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    product.title,
                    style: const TextStyle(
                      fontSize: 24,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    'Категория: ${product.category.replaceAll('-', ' ')}',
                    style: const TextStyle(
                      color: Color(0xFF7D6266),
                      fontSize: 14,
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Цена: ${product.price.toStringAsFixed(2)}',
                    style: const TextStyle(
                      fontSize: 22,
                      fontWeight: FontWeight.w600,
                      color: mainColor,
                    ),
                  ),
                  if (product.rating != null) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        const Icon(
                          Icons.star_rounded,
                          color: mainColor,
                          size: 22,
                        ),
                        Text(
                          ' Рейтинг: ${product.rating!.toStringAsFixed(1)}',
                          style: const TextStyle(fontSize: 16),
                        ),
                      ],
                    ),
                  ],
                  const SizedBox(height: 24),
                  const Text(
                    'Описание',
                    style: TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    product.description.isEmpty
                        ? 'Описание отсутствует.'
                        : product.description,
                    style: const TextStyle(fontSize: 16, height: 1.45),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
