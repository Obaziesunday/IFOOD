// IFOOD on-device vision (web). Loads TensorFlow.js + COCO-SSD + MobileNet lazily —
// only when the user takes a photo — and returns ingredient guesses with confidence.
// Runs entirely in the browser; works offline once the model files are cached.
(function () {
  const base = new URL('vision/', document.baseURI).href;
  let ready = null;

  function script(src) {
    return new Promise((resolve, reject) => {
      const s = document.createElement('script');
      s.src = base + src;
      s.onload = resolve;
      s.onerror = () => reject(new Error('failed to load ' + src));
      document.head.appendChild(s);
    });
  }

  function load() {
    if (!ready) {
      ready = (async () => {
        await script('tf.min.js');
        await script('coco-ssd.min.js');
        await script('mobilenet.min.js');
        const [det, cls] = await Promise.all([
          cocoSsd.load({ modelUrl: base + 'coco/model.json' }),
          mobilenet.load({ version: 2, alpha: 1.0, modelUrl: base + 'mobilenet/model.json', inputRange: [0, 1] }),
        ]);
        return { det, cls };
      })();
      ready.catch(() => { ready = null; });
    }
    return ready;
  }

  // COCO object classes that are ingredients.
  const COCO = { banana: 'Banana', apple: 'Apple', orange: 'Orange', broccoli: 'Broccoli', carrot: 'Carrot', 'hot dog': 'Sausages' };

  // ImageNet class name fragments → ingredient names used by the app.
  const IMAGENET = [
    ['granny smith', 'Apple'], ['strawberry', 'Strawberry'], ['orange', 'Orange'], ['lemon', 'Lemon'], ['banana', 'Banana'],
    ['pineapple', 'Pineapple'], ['pomegranate', 'Pomegranate'], ['fig', 'Fig'], ['jackfruit', 'Jackfruit'], ['custard apple', 'Custard apple'],
    ['head cabbage', 'Cabbage'], ['broccoli', 'Broccoli'], ['cauliflower', 'Cauliflower'], ['zucchini', 'Courgette'],
    ['spaghetti squash', 'Squash'], ['acorn squash', 'Squash'], ['butternut squash', 'Butternut squash'], ['cucumber', 'Cucumber'],
    ['artichoke', 'Artichoke'], ['bell pepper', 'Bell pepper'], ['cardoon', 'Celery'], ['mushroom', 'Mushroom'], ['agaric', 'Mushroom'],
    ['bolete', 'Mushroom'], ['hen-of-the-woods', 'Mushroom'], ['corn', 'Sweetcorn'], ['ear, spike', 'Sweetcorn'],
    ['french loaf', 'Bread'], ['bagel', 'Bread'], ['pretzel', 'Bread'], ['dough', 'Flour'], ['meat loaf', 'Minced beef'],
    ['guacamole', 'Avocado'], ['carbonara', 'Pasta'], ['tench', 'Fish'], ['coho', 'Fish'], ['barracouta', 'Fish'], ['sturgeon', 'Fish'],
    ['crayfish', 'Prawns'], ['lobster', 'Prawns'], ['king crab', 'Crab'], ['dungeness crab', 'Crab'], ['rock crab', 'Crab'],
    ['milk can', 'Milk'], ['eggnog', 'Milk'], ['hotdog', 'Sausages'], ['cheeseburger', 'Minced beef'], ['potpie', 'Flour'],
    ['ice cream', 'Ice cream'], ['chocolate sauce', 'Chocolate'], ['red wine', 'Red wine vinegar'], ['buckeye', 'Chestnuts'],
  ];
  function mapImagenet(name) {
    const n = name.toLowerCase();
    for (const [k, v] of IMAGENET) if (n.split(',').some((p) => p.trim() === k || p.trim().startsWith(k))) return v;
    return null;
  }

  function crop(img, x, y, w, h) {
    const c = document.createElement('canvas');
    c.width = 224; c.height = 224;
    c.getContext('2d').drawImage(img, x, y, w, h, 0, 0, 224, 224);
    return c;
  }

  async function detect(dataUrl) {
    const { det, cls } = await load();
    const img = new Image();
    img.src = dataUrl;
    await img.decode();
    const W = img.naturalWidth, H = img.naturalHeight;
    const found = {};
    const add = (name, p, how) => {
      if (!name || p < 0.12) return;
      if (!found[name] || found[name].confidence < p) found[name] = { name, confidence: Math.min(0.99, p), source: how };
    };
    // 1. Object detection: ingredient objects + regions to classify.
    const boxes = await det.detect(img, 30, 0.25);
    const regions = [];
    for (const b of boxes) {
      add(COCO[b.class], b.score, 'object');
      if (b.class !== 'person') regions.push(b.bbox);
    }
    // 2. Classify each detected object, a 3×3 grid of tiles and the whole photo.
    for (let gy = 0; gy < 3; gy++) for (let gx = 0; gx < 3; gx++) regions.push([gx * W / 3, gy * H / 3, W / 3, H / 3]);
    regions.push([0, 0, W, H]);
    for (const [x, y, w, h] of regions.slice(0, 24)) {
      if (w < 24 || h < 24) continue;
      const preds = await cls.classify(crop(img, x, y, w, h), 5);
      for (const p of preds) add(mapImagenet(p.className), p.probability, 'classifier');
    }
    return Object.values(found).sort((a, b) => b.confidence - a.confidence);
  }

  window.ifoodVision = {
    available: true,
    // Returns a JSON string: [{name, confidence (0-1), source}]
    detectIngredients: async (dataUrl) => JSON.stringify(await detect(dataUrl)),
    warmUp: () => load().then(() => true, () => false),
  };
})();
