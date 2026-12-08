#!/usr/bin/env python3
"""The 7 IFOOD photo rules, as automatic checks (used by audit_images.py and for new candidates).

  1 resolution   original width >= 1000 px (checked from the source's metadata, not here)
  2 blurry       variance of the Laplacian too low
  3 people       a person, face or hand (MediaPipe object/face/hand models)
  4 setting      kitchen / stove / pot / street / market scene instead of a plated dish
  5 lighting     too dark, blown out, or a strong yellow/orange cast
  6 text         watermark, caption, logo or menu text (RapidOCR)
  7 wrong dish   not automatic: by-eye review (see audit report)

Models: MediaPipe task files in $IFOOD_MODELS (default: the session scratchpad/models), downloaded from
storage.googleapis.com/mediapipe-models (efficientdet_lite2, blaze_face_short_range, hand_landmarker,
efficientnet_lite2).
"""
import os

import numpy as np
from PIL import Image

MODELS = os.environ.get('IFOOD_MODELS', '/tmp/claude-0/-home-user-ifood/4c9e7fc8-a8f4-552c-a431-d2ca629db73c/scratchpad/models')

# COCO objects (efficientdet) that mean "not a clean plated-dish photo".
SCENE_OBJECTS = {'oven', 'sink', 'refrigerator', 'microwave', 'toaster', 'car', 'truck', 'bus', 'motorcycle',
                 'bicycle', 'chair', 'couch', 'bed', 'tv', 'laptop', 'cell phone', 'dog', 'cat', 'bird',
                 'umbrella', 'bench', 'potted plant', 'traffic light', 'backpack', 'handbag'}
# ImageNet labels (efficientnet) that mean kitchen / cooking / market / outdoors.
SCENE_LABELS = {'stove', 'caldron', 'Dutch oven', 'wok', 'frying pan', 'grocery store', 'restaurant',
                'barbershop', 'shoe shop', 'tobacco shop', 'butcher shop', 'confectionery', 'bakery',
                'dishwasher', 'microwave', 'refrigerator', 'rotisserie', 'crate', 'barrow', 'pot',
                'stretcher', 'patio', 'street sign', 'cinema', 'menu', 'web site', 'comic book',
                'packet', 'carton', 'pop bottle', 'beer bottle', 'water bottle', 'bucket', 'mixing bowl',
                'shopping basket', 'hamper', 'lakeside', 'seashore', 'valley', 'cliff', 'alp'}

_m = {}


def _models():
    if _m:
        return _m
    from mediapipe.tasks.python import BaseOptions, vision
    p = lambda f: BaseOptions(model_asset_path=os.path.join(MODELS, f))
    _m['det'] = vision.ObjectDetector.create_from_options(vision.ObjectDetectorOptions(base_options=p('efficientdet_lite2.tflite'), score_threshold=0.35, max_results=15))
    _m['face'] = vision.FaceDetector.create_from_options(vision.FaceDetectorOptions(base_options=p('blaze_face_short_range.tflite'), min_detection_confidence=0.8))
    _m['hand'] = vision.HandLandmarker.create_from_options(vision.HandLandmarkerOptions(base_options=p('hand_landmarker.task'), num_hands=2, min_hand_detection_confidence=0.6))
    _m['cls'] = vision.ImageClassifier.create_from_options(vision.ImageClassifierOptions(base_options=p('efficientnet_lite2.tflite'), max_results=3))
    from rapidocr_onnxruntime import RapidOCR
    _m['ocr'] = RapidOCR()
    return _m


def basics(img):
    g = np.asarray(img.convert('L').resize((256, 192)), dtype=np.float32)
    bright = float(g.mean())
    lap = g[1:-1, 1:-1] * 4 - g[:-2, 1:-1] - g[2:, 1:-1] - g[1:-1, :-2] - g[1:-1, 2:]
    sharp = float(lap.var())
    a = np.asarray(img.resize((128, 96)), dtype=np.float32)
    rg, yb = a[..., 0] - a[..., 1], 0.5 * (a[..., 0] + a[..., 1]) - a[..., 2]
    colour = float(np.sqrt(rg.std() ** 2 + yb.std() ** 2) + 0.3 * np.sqrt(rg.mean() ** 2 + yb.mean() ** 2))
    # Colour cast of the brightest third (background / highlights): strongly yellow-orange = tungsten light.
    hi = a[np.asarray(img.convert('L').resize((128, 96))) >= np.percentile(g, 66)]
    cast = float((0.5 * (hi[:, 0] + hi[:, 1]) - hi[:, 2]).mean()) if len(hi) else 0.0
    clipped = float((g > 250).mean())
    return dict(bright=round(bright, 1), sharp=round(sharp, 1), colour=round(colour, 1), cast=round(cast, 1), clipped=round(clipped, 3))


def analyze(img):
    """img: PIL RGB. Returns measurements + the list of rules it fails (2-6)."""
    import mediapipe as mp
    m = _models()
    r = basics(img)
    w, h = img.size
    arr = np.ascontiguousarray(np.asarray(img.convert('RGB')))
    mi = mp.Image(image_format=mp.ImageFormat.SRGB, data=arr)
    dets = [(d.categories[0].category_name, d.categories[0].score, d.bounding_box.width * d.bounding_box.height / (w * h))
            for d in m['det'].detect(mi).detections]
    r['objects'] = [f'{n}:{s:.2f}:{a:.2f}' for n, s, a in dets]
    person = max([s for n, s, a in dets if n == 'person' and a > 0.01] or [0])
    faces = len(m['face'].detect(mi).detections)
    hands = len(m['hand'].detect(mi).hand_landmarks)
    labels = [(c.category_name, c.score) for c in m['cls'].classify(mi).classifications[0].categories]
    r['labels'] = [f'{n}:{s:.2f}' for n, s in labels]
    ocr, _ = m['ocr'](arr[:, :, ::-1])
    words = []
    for item in ocr or []:
        try:
            box, t, s = item[0], str(item[1]), float(item[2])
        except (ValueError, TypeError, IndexError):
            continue
        if s > 0.75 and len(t.strip()) >= 3:
            words.append((t, s, box))
    r['text'] = [t for t, _, _ in words][:8]
    r['person'], r['faces'], r['hands'] = round(person, 2), faces, hands

    fails = []
    if r['sharp'] < 120:
        fails.append('2 blurry')
    if person >= 0.5 or faces or hands:
        fails.append('3 person')
    scene = [n for n, s, a in dets if n in SCENE_OBJECTS and s >= 0.5] + [n for n, s in labels if n in SCENE_LABELS and s >= 0.3]
    if scene:
        fails.append('4 setting: ' + ', '.join(sorted(set(scene))))
    if r['bright'] < 75 or r['bright'] > 228 or r['cast'] > 55 or r['clipped'] > 0.35:
        fails.append('5 lighting')
    if len(words) >= 2 or any(len(t) >= 6 for t, _, _ in words):
        fails.append('6 text')
    r['fails'] = fails
    return r
