import 'dart:typed_data';

class ViewportMetrics {
  const ViewportMetrics({
    required this.cssWidth,
    required this.cssHeight,
    required this.devicePixelRatio,
    required this.scrollX,
    required this.scrollY,
    required this.docWidth,
    required this.docHeight,
    this.visualViewportScale = 1.0,
    this.visualViewportOffsetLeft = 0.0,
    this.visualViewportOffsetTop = 0.0,
  });

  final double cssWidth;
  final double cssHeight;
  final double devicePixelRatio;
  final double scrollX;
  final double scrollY;
  final double docWidth;
  final double docHeight;
  final double visualViewportScale;
  final double visualViewportOffsetLeft;
  final double visualViewportOffsetTop;

  /// Converts a screenshot pixel coordinate into CSS viewport coordinate
  /// so Phase 2 multimodal vision models can target clicks accurately.
  (double x, double y) screenshotToCss(double px, double py) {
    final scale = devicePixelRatio * visualViewportScale;
    if (scale <= 0) return (px, py);
    return (
      (px / scale) + visualViewportOffsetLeft,
      (py / scale) + visualViewportOffsetTop,
    );
  }

  factory ViewportMetrics.fromJson(Map<dynamic, dynamic> json) {
    return ViewportMetrics(
      cssWidth: (json['cssWidth'] as num? ?? 0).toDouble(),
      cssHeight: (json['cssHeight'] as num? ?? 0).toDouble(),
      devicePixelRatio: (json['devicePixelRatio'] as num? ?? 1).toDouble(),
      scrollX: (json['scrollX'] as num? ?? 0).toDouble(),
      scrollY: (json['scrollY'] as num? ?? 0).toDouble(),
      docWidth: (json['docWidth'] as num? ?? 0).toDouble(),
      docHeight: (json['docHeight'] as num? ?? 0).toDouble(),
      visualViewportScale:
          (json['visualViewportScale'] as num? ?? 1).toDouble(),
      visualViewportOffsetLeft:
          (json['visualViewportOffsetLeft'] as num? ?? 0).toDouble(),
      visualViewportOffsetTop:
          (json['visualViewportOffsetTop'] as num? ?? 0).toDouble(),
    );
  }
}

/// Phase 1 tab thumbnail + Phase 2 Vision capture payload.
class ViewportCapture {
  const ViewportCapture({
    required this.bytes,
    required this.url,
    required this.capturedAt,
    this.metrics,
  });

  final Uint8List bytes;
  final String url;
  final DateTime capturedAt;
  final ViewportMetrics? metrics;
}

class ElementBounds {
  const ElementBounds({
    required this.x,
    required this.y,
    required this.width,
    required this.height,
  });

  final double x;
  final double y;
  final double width;
  final double height;

  double get centerX => x + width / 2;
  double get centerY => y + height / 2;

  factory ElementBounds.fromJson(Map<dynamic, dynamic> json) => ElementBounds(
        x: (json['x'] as num? ?? 0).toDouble(),
        y: (json['y'] as num? ?? 0).toDouble(),
        width: (json['width'] as num? ?? 0).toDouble(),
        height: (json['height'] as num? ?? 0).toDouble(),
      );
}

/// Phase 2 Set-of-Mark interactive element node extracted from live DOM + Shadow DOM.
class InteractiveElementNode {
  const InteractiveElementNode({
    required this.id,
    required this.tag,
    required this.role,
    required this.label,
    this.href,
    required this.cssRect,
    required this.pixelRect,
  });

  final int id;
  final String tag;
  final String role;
  final String label;
  final String? href;
  final ElementBounds cssRect;
  final ElementBounds pixelRect;

  factory InteractiveElementNode.fromJson(Map<dynamic, dynamic> json) {
    return InteractiveElementNode(
      id: (json['id'] as num).toInt(),
      tag: json['tag'] as String? ?? '',
      role: json['role'] as String? ?? '',
      label: json['label'] as String? ?? '',
      href: json['href'] as String?,
      cssRect: ElementBounds.fromJson(
        (json['cssRect'] as Map?) ?? const {},
      ),
      pixelRect: ElementBounds.fromJson(
        (json['pixelRect'] as Map?) ?? const {},
      ),
    );
  }
}

/// Phase 2 Page Context payload (also used for Reading List excerpt extraction).
class PageContextSnapshot {
  const PageContextSnapshot({
    required this.url,
    required this.title,
    this.canonicalUrl,
    this.description = '',
    this.faviconUrl,
    this.themeColorHex,
    this.selection = '',
    this.textExcerpt = '',
  });

  final String url;
  final String title;
  final String? canonicalUrl;
  final String description;
  final String? faviconUrl;
  final String? themeColorHex;
  final String selection;
  final String textExcerpt;

  factory PageContextSnapshot.fromJson(Map<dynamic, dynamic> json) {
    return PageContextSnapshot(
      url: json['url'] as String? ?? '',
      title: json['title'] as String? ?? '',
      canonicalUrl: json['canonicalUrl'] as String?,
      description: json['description'] as String? ?? '',
      faviconUrl: json['faviconUrl'] as String?,
      themeColorHex: json['themeColorHex'] as String?,
      selection: json['selection'] as String? ?? '',
      textExcerpt: json['textExcerpt'] as String? ?? '',
    );
  }
}

/// Phase 2 Human-like Page Action primitives.
sealed class PageAction {
  const PageAction();
  Map<String, Object?> toJson();
}

class ClickAtAction extends PageAction {
  const ClickAtAction(this.cssX, this.cssY);
  final double cssX;
  final double cssY;

  @override
  Map<String, Object?> toJson() => {'kind': 'clickAt', 'x': cssX, 'y': cssY};
}

class ClickElementAction extends PageAction {
  const ClickElementAction(this.elementId);
  final int elementId;

  @override
  Map<String, Object?> toJson() =>
      {'kind': 'clickElement', 'elementId': elementId};
}

class TypeTextAction extends PageAction {
  const TypeTextAction({
    this.elementId,
    required this.text,
    this.submit = false,
  });
  final int? elementId;
  final String text;
  final bool submit;

  @override
  Map<String, Object?> toJson() => {
        'kind': 'typeText',
        'elementId': elementId,
        'text': text,
        'submit': submit,
      };
}

class ScrollByAction extends PageAction {
  const ScrollByAction({this.dx = 0, this.dy = 0, this.smooth = true});
  final double dx;
  final double dy;
  final bool smooth;

  @override
  Map<String, Object?> toJson() => {
        'kind': 'scrollBy',
        'dx': dx,
        'dy': dy,
        'smooth': smooth,
      };
}
