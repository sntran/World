// The test of the compressed files of World (plan 0023, R5): the loader of
// three.js with the decoder of meshoptimizer reads `World.Compress.glb/1`
// of a file, and gives the same meshes and the same clip as the file.
// `test/world/compress_test.exs` checks that World writes the same bytes.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { AnimationMixer, Quaternion } from 'three';
import { GLTFLoader } from 'three/addons/loaders/GLTFLoader.js';
import { MeshoptDecoder } from 'three/addons/libs/meshopt_decoder.module.js';

const fixture = (name) => {
  const bytes = readFileSync(new URL(`fixtures/meshopt/${name}`, import.meta.url));
  return bytes.buffer.slice(bytes.byteOffset, bytes.byteOffset + bytes.byteLength);
};

// The most that a number of an attribute can move.
const MOST = { position: 1.2e-4, normal: 0.006, uv: 1e-4, color: 2e-5, skinWeight: 0.008, _fur: 4e-5, _fur_dir: 0.005, _finish: 0, _light: 0 };

function near(name, a, b, most) {
  assert.equal(a.count, b.count, name);
  for (let i = 0; i < a.count; i += 1)
    for (let k = 0; k < a.itemSize; k += 1) assert.ok(Math.abs(a.getComponent(i, k) - b.getComponent(i, k)) <= most, `${name} ${i}`);
}

// The corners of the triangles, each triangle from its lowest corner.
function triangles(index) {
  const out = [];
  for (let i = 0; i < index.count; i += 3) {
    const t = [index.getX(i), index.getX(i + 1), index.getX(i + 2)];
    const low = t.indexOf(Math.min(...t));
    out.push([t[low], t[(low + 1) % 3], t[(low + 2) % 3]].join());
  }
  return out;
}

test('the loader of three.js reads a compressed file as the file with no compression', async () => {
  const loader = new GLTFLoader().setMeshoptDecoder(MeshoptDecoder);
  const [a, b] = await Promise.all(['thing.glb', 'thing.meshopt.glb'].map((name) => loader.parseAsync(fixture(name), '')));

  for (const name of ['tube', 'wall']) {
    const [p, q] = [a, b].map((gltf) => gltf.scene.getObjectByName(name));
    assert.deepEqual(Object.keys(p.geometry.attributes).sort(), Object.keys(q.geometry.attributes).sort());
    assert.deepEqual(triangles(q.geometry.index), triangles(p.geometry.index));
    for (const [key, most] of Object.entries(MOST))
      if (p.geometry.attributes[key]) near(key, p.geometry.attributes[key], q.geometry.attributes[key], most);
  }

  const [p, q] = [a, b].map((gltf) => gltf.scene.getObjectByName('tube'));
  assert.deepEqual(q.morphTargetDictionary, p.morphTargetDictionary);
  near('shape', p.geometry.morphAttributes.position[0], q.geometry.morphAttributes.position[0], 1e-4);

  // The clip: the same turn of the bone at each time.
  const turns = [a, b].map((gltf) => {
    const mixer = new AnimationMixer(gltf.scene);
    mixer.clipAction(gltf.animations[0]).play();
    return [0.1, 0.33, 0.7].map((t) => {
      mixer.setTime(t);
      return new Quaternion().copy(gltf.scene.getObjectByName('high').quaternion);
    });
  });
  turns[0].forEach((turn, i) => turn.toArray().forEach((v, k) => assert.ok(Math.abs(v - turns[1][i].toArray()[k]) < 0.0005)));
  assert.ok(turns[0][0].angleTo(turns[0][2]) > 0.1);
});

test('the loader refuses a compressed file with no decoder: a viewer never shows it wrong', async () => {
  await assert.rejects(new GLTFLoader().parseAsync(fixture('thing.meshopt.glb'), ''), /setMeshoptDecoder/);
});
