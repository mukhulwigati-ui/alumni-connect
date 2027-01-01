import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:url_launcher/url_launcher.dart';
import 'package:visibility_detector/visibility_detector.dart';

import 'post_photo.dart';

/// Only a public post can call the card resolver; the server independently
/// resolves the URL from that post and repeats its public visibility check.
Uri? famPreviewLink(String body) {
  for (final match in RegExp(r'https://[^\s<>"\x27]+', caseSensitive: false).allMatches(body)) {
    final raw = match.group(0)!.replaceFirst(RegExp(r'[.,;!?)\]]+$'), '');
    final url = Uri.tryParse(raw);
    if (url == null || raw.length > 2048 || raw.contains('\\') ||
        url.scheme != 'https' || url.userInfo.isNotEmpty || url.hasPort ||
        url.hasQuery || url.hasFragment) continue;
    final host = url.host.toLowerCase();
    if (!RegExp(r'^(?:[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?\.)+[a-z]{2,63}$').hasMatch(host) ||
        RegExp(r'\.(local|localhost|internal|invalid|test|example|onion)$').hasMatch(host) ||
        const ['famedia.web.id','fam-media-api.mukhulwigati.workers.dev','youtu.be','youtube.com',
          'www.youtube.com','m.youtube.com','music.youtube.com'].contains(host) ||
        host.endsWith('.famedia.web.id') ||
        RegExp(r'(?:^|\.)(?:supabase\.co|workers\.dev|pages\.dev)$').hasMatch(host)) continue;
    final path = url.path;
    if (RegExp(r'(?:^|/)(?:auth|login|signin|sign-in|oauth|callback|reset|recover|password|verify|activate|invite|checkout|payment|token|admin)(?:/|$)', caseSensitive:false).hasMatch(path) ||
        RegExp(r'[\x00-\x20\\?#]|[A-Za-z0-9_-]{64,}').hasMatch(path)) continue;
    return url.replace(path:path.isEmpty ? '/' : path);
  }
  return null;
}

class FamLinkCard {
  const FamLinkCard({required this.title, this.image});
  final String title;
  final Uint8List? image;
}

class _CardCache {
  _CardCache(this.future) : expiry = DateTime.now().add(const Duration(minutes: 5));
  final Future<FamLinkCard?> future;
  final DateTime expiry;
}

class FamLinkPreview extends StatefulWidget {
  const FamLinkPreview({super.key,required this.postId,required this.target,
    required this.isPublic,this.manual = false,this.loadCard});
  final String postId;
  final Uri target;
  final bool isPublic;
  final bool manual;
  final Future<FamLinkCard?> Function(String,Uri)? loadCard;
  @override
  State<FamLinkPreview> createState() => _FamLinkPreviewState();
}

class _FamLinkPreviewState extends State<FamLinkPreview> {
  static const _maxImage = 384*1024;
  static const _maxResponse = 530000;
  static final _cache = <String,_CardCache>{};
  Future<FamLinkCard?>? _future;
  Object _visibilityIdentity = Object();
  bool get _valid => widget.isPublic &&
    RegExp(r'^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$').hasMatch(widget.postId) &&
    (widget.loadCard != null || PostPhotoClient.enabled);
  @override
  void didUpdateWidget(covariant FamLinkPreview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.postId != widget.postId || oldWidget.target != widget.target ||
        oldWidget.isPublic != widget.isPublic || oldWidget.manual != widget.manual) {
      _future = null;
      // Reset the detector on changed content even if the row stays visible.
      _visibilityIdentity = Object();
    }
  }
  Future<FamLinkCard?> _fetch() async {
    final client = http.Client();
    final postId = widget.postId;
    final expected = widget.target;
    try {
      final response = await client.send(http.Request('GET',
        PostPhotoClient.base!.resolve('/link-preview/$postId')))
        .timeout(const Duration(seconds:8));
      if (response.statusCode != 200 ||
          (response.contentLength ?? 0) > _maxResponse) return null;
      final builder = BytesBuilder();
      await (() async {
        await for (final chunk in response.stream) {
          if (builder.length + chunk.length > _maxResponse) throw const FormatException('Preview too large');
          builder.add(chunk);
        }
      })().timeout(const Duration(seconds:8));
      final data = jsonDecode(utf8.decode(builder.takeBytes()));
      if (data is! Map || data['url'] is! String || data['title'] is! String) return null;
      final target = Uri.tryParse(data['url'] as String);
      if (target != expected || (data['title'] as String).trim().isEmpty ||
          (data['title'] as String).length > 320) return null;
      Uint8List? image;
      final encoded = data['image'];
      if (encoded is String && encoded.length <= (_maxImage*4/3).ceil()+4) {
        try {
          final bytes = base64Decode(encoded);
          if (bytes.length <= _maxImage && PostPhotoClient.isSupportedPhoto(bytes)) image = bytes;
        } catch (_) { /* The title remains usable. */ }
      }
      return FamLinkCard(title:data['title'] as String,image:image);
    } catch (_) { return null; }
    finally { client.close(); }
  }
  void _start() {
    if (!_valid || _future != null || !mounted) return;
    final key = '${widget.postId}|${widget.target}';
    _cache.removeWhere((_,entry)=>entry.expiry.isBefore(DateTime.now()));
    if (!_cache.containsKey(key) && _cache.length >= 16) _cache.remove(_cache.keys.first);
    final loader = widget.loadCard;
    final future = loader != null
      ? Future<FamLinkCard?>.sync(()=>loader(widget.postId,widget.target)).catchError((Object _)=>null)
      : _cache.putIfAbsent(key,()=>_CardCache(_fetch())).future;
    setState(() { _future = future; });
  }
  Future<void> _open() async {
    try {
      if (await launchUrl(widget.target,mode:LaunchMode.externalApplication)) return;
    } catch (_) {}
    if (mounted) ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content:Text('Tautan tidak dapat dibuka.')));
  }
  @override
  Widget build(BuildContext context) {
    if (!_valid) return const SizedBox.shrink();
    final colors = Theme.of(context).colorScheme;
    return VisibilityDetector(key:ObjectKey(_visibilityIdentity),onVisibilityChanged:(info) {
      if (!widget.manual && info.visibleFraction > 0) _start();
    },child: _future == null
      ? Padding(padding:const EdgeInsets.only(top:6),child:widget.manual
          ? TextButton.icon(onPressed:_start,icon:const Icon(Icons.link),label:const Text('Tampilkan pratinjau tautan'))
          : const SizedBox(width:double.infinity,height:1))
      : FutureBuilder<FamLinkCard?>(key:ValueKey('${widget.postId}|${widget.target}'),future:_future,builder:(context,snapshot) {
        final card = snapshot.data;
        if (card == null) return const SizedBox.shrink();
        return Padding(padding:const EdgeInsets.only(top:8),child:Semantics(
          link:true,label:'Buka ${card.title}, ${widget.target.host}',
          child:Material(color:colors.surface,shape:RoundedRectangleBorder(
            borderRadius:BorderRadius.circular(12),side:BorderSide(color:colors.outlineVariant)),
            clipBehavior:Clip.antiAlias,child:InkWell(onTap:_open,child:Column(
            crossAxisAlignment:CrossAxisAlignment.start,children:[
              if (card.image != null) ConstrainedBox(constraints:const BoxConstraints(maxHeight:260),
                child:Image.memory(card.image!,fit:BoxFit.cover,width:double.infinity,cacheWidth:720,
                errorBuilder:(_,__,___)=>const SizedBox.shrink())),
              Padding(padding:const EdgeInsets.fromLTRB(12,10,12,12),child:Column(
                crossAxisAlignment:CrossAxisAlignment.start,children:[
                  Text(widget.target.host,style:TextStyle(fontSize:12,color:colors.onSurfaceVariant),
                    maxLines:1,overflow:TextOverflow.ellipsis),
                  const SizedBox(height:4),
                  Text(card.title,style:TextStyle(fontSize:15,fontWeight:FontWeight.w700,color:colors.onSurface),
                    maxLines:2,overflow:TextOverflow.ellipsis),
                ])),
            ]))))); }));
  }
}
