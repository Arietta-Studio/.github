// The assistant's light, live: a ball of slow, milky light whose outline moves with the voice, drawn by the graphics card.
// Blue while it listens, lilac into coral while it thinks, bright lilac while it speaks.
//   const light = Light(canvas)   light.is("speaking")   light.voice([loudness, low, middle, high, air])   light.stop()
// Light(canvas) is null where the browser has no WebGL: the page keeps its still picture.
window.Light = (canvas) => {
  "use strict";
  const LOOKS = {  // its shade, body and glow; how bright; how fast it turns
    connecting: [[.12, .13, .33], [.42, .42, .72], [.84, .80, .97], .5, .5],
    listening: [[.09, .13, .36], [.24, .48, .70], [.76, .88, .99], .62, .3],
    thinking: [[.21, .13, .35], [.70, .50, .64], [1, .80, .75], .75, 1.6],
    speaking: [[.17, .15, .44], [.60, .51, .79], [.97, .93, 1], .95, .6],
    ended: [[.10, .09, .20], [.25, .24, .42], [.6, .58, .75], .2, .1],
  };
  const DRAW = `precision highp float;
uniform vec2 size; uniform float time, turn, bright, loud; uniform vec4 bands; uniform vec3 shade, body, glow;
float hash(vec3 p) { p = fract(p * .3183099 + .1); p *= 17.; return fract(p.x * p.y * p.z * (p.x + p.y + p.z)); }
float noise(vec3 x) {
  vec3 i = floor(x), f = fract(x); f = f * f * f * (f * (f * 6. - 15.) + 10.);
  return mix(mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x), mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
             mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x), mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1)), f.x), f.y), f.z);
}
float clouds(vec3 p) { float s = 0., a = .5; for (int n = 0; n < 5; n++) { s += a * noise(p); p = p * 2.02 + 11.3; a *= .5; } return s; }
void main() {
  vec2 p = (gl_FragCoord.xy - .5 * size) / min(size.x, size.y);
  float far = length(p), a = atan(p.y, p.x);
  float edge = .205 + .004 * sin(time * .9) + .022 * loud + .016 * bands.x * sin(2. * a + time * 1.2) + .012 * bands.y * sin(3. * a - time * 1.7)
    + .008 * bands.z * sin(5. * a + time * 2.3) + .004 * bands.w * sin(9. * a - time * 3.1);
  vec2 q = p / edge; float in2 = dot(q, q), px = 1.5 / min(size.x, size.y);
  vec3 col = vec3(0); float ball = 1. - smoothstep(-px, px, far - edge);
  if (in2 < 1.08) {
    float z = sqrt(max(0., 1. - in2)), c = cos(turn), s = sin(turn);
    vec3 n = vec3(q, z), w = vec3(c * n.x + s * n.z, n.y, c * n.z - s * n.x);          // a point of the ball, turned
    float veil = clouds(w * 1.7 + vec3(0, time * .05, 0));
    veil = clouds(w * 2.1 + 1.6 * veil + vec3(time * .03, 0, -time * .04));             // milk stirred into light
    float lit = .5 + .5 * dot(n, normalize(vec3(-.45, .6, .66)));                       // lit from the upper left
    float core = exp(-2.2 * dot(q - vec2(-.16, .2), q - vec2(-.16, .2)));
    float light = .24 + .32 * lit * lit + .42 * core + .48 * (veil - .47) + .2 * loud;
    col = mix(shade, body, smoothstep(.08, .62, light));
    col = mix(col, glow, .92 * smoothstep(.56, 1.12, light));
    col *= .72 + .34 * bright + .12 * loud;
    float rim = pow(1. - z, 3.);
    col += mix(glow, .5 + .5 * cos(6.2832 * (vec3(0, .33, .67) + a / 6.2832 + time * .03)), .25) * rim * (.30 + .35 * loud);
    vec3 g = w * 9. + time * .03, cell = floor(g), at = vec3(hash(cell), hash(cell + 7.), hash(cell + 13.)) * .6 + .2;
    float dust = exp(-90. * dot(g - cell - at, g - cell - at)) * step(.72, hash(cell + 3.)) * (.55 + .45 * sin(time * 1.3 + 40. * at.x));
    col += glow * dust * .8 * z * bright;                                               // specks that twinkle
  }
  float out_ = max(far - edge, 0.), fade = smoothstep(.495, .27, far);
  float halo = (exp(-out_ * 9.) * (.26 + .28 * bright + .4 * loud) + exp(-out_ * 26.) * .25 * bright) * fade;
  float ring = exp(-pow((far - edge * 1.35) / .0021, 2.)) * (.07 + .3 * loud + .1 * bright) * (.3 + .7 * pow(.5 + .5 * sin(a - time * .4), 3.)) * fade;
  vec3 air = mix(body, glow, .4) * halo + glow * ring;
  col = col * ball + air * (1. - ball);
  col = max(col + (fract(sin(dot(gl_FragCoord.xy, vec2(12.9898, 78.233)) + time) * 43758.5453) - .5) / 140., 0.);
  gl_FragColor = vec4(col, clamp(max(ball, max(col.r, max(col.g, col.b))), 0., 1.));
}`;
  const gl = canvas.getContext("webgl", { premultipliedAlpha: true, antialias: false });
  if (!gl) return null;
  const program = gl.createProgram();
  for (const [kind, text] of [[gl.VERTEX_SHADER, "attribute vec2 at; void main() { gl_Position = vec4(at, 0, 1); }"], [gl.FRAGMENT_SHADER, DRAW]]) {
    const shader = gl.createShader(kind);
    gl.shaderSource(shader, text);
    gl.compileShader(shader);
    gl.attachShader(program, shader);
  }
  gl.linkProgram(program);
  if (!gl.getProgramParameter(program, gl.LINK_STATUS)) return null;
  gl.useProgram(program);
  gl.bindBuffer(gl.ARRAY_BUFFER, gl.createBuffer());
  gl.bufferData(gl.ARRAY_BUFFER, new Float32Array([-1, -1, 1, -1, -1, 1, 1, 1]), gl.STATIC_DRAW);
  gl.enableVertexAttribArray(0);
  gl.bindAttribLocation(program, 0, "at");
  gl.vertexAttribPointer(gl.getAttribLocation(program, "at"), 2, gl.FLOAT, false, 0, 0);
  const spot = (name) => gl.getUniformLocation(program, name);
  const spots = Object.fromEntries(["size", "time", "turn", "bright", "loud", "bands", "shade", "body", "glow"].map((name) => [name, spot(name)]));

  const calm = matchMedia("(prefers-reduced-motion: reduce)").matches ? .2 : 1;
  const now = structuredClone(LOOKS.connecting), heard = [0, 0, 0, 0, 0], level = [0, 0, 0, 0, 0];
  let goal = LOOKS.connecting, time = 40, turn = 2, last = 0, next = 0;
  const near = (from, to, share) => from + (to - from) * share;
  function draw(clock) {
    next = requestAnimationFrame(draw);
    const passed = Math.min(.05, (clock - (last || clock)) / 1000), step = passed * 60;
    last = clock;
    const w = Math.round(canvas.clientWidth * Math.min(devicePixelRatio, 1.6)), h = Math.round(canvas.clientHeight * Math.min(devicePixelRatio, 1.6));
    if (!w || !h) return;
    if (canvas.width !== w || canvas.height !== h) { canvas.width = w; canvas.height = h; gl.viewport(0, 0, w, h); }
    for (let n = 0; n < 3; n++) for (let c = 0; c < 3; c++) now[n][c] = near(now[n][c], goal[n][c], 1 - .95 ** step);
    now[3] = near(now[3], goal[3], 1 - .95 ** step);
    now[4] = near(now[4], goal[4], 1 - .97 ** step);
    heard.forEach((to, n) => { level[n] = near(level[n], to * calm, 1 - (to > level[n] ? .62 : .87) ** step); });
    time += passed * calm;
    turn += passed * now[4] * .35 * calm;
    gl.uniform2f(spots.size, w, h);
    gl.uniform1f(spots.time, time);
    gl.uniform1f(spots.turn, turn);
    gl.uniform1f(spots.bright, now[3]);
    gl.uniform1f(spots.loud, level[0]);
    gl.uniform4f(spots.bands, level[1], level[2], level[3], level[4]);
    gl.uniform3fv(spots.shade, now[0]);
    gl.uniform3fv(spots.body, now[1]);
    gl.uniform3fv(spots.glow, now[2]);
    gl.drawArrays(gl.TRIANGLE_STRIP, 0, 4);
  }
  next = requestAnimationFrame(draw);
  return {
    is(name) { goal = LOOKS[name] || LOOKS.listening; },
    voice(levels) { heard.forEach((_, n) => { heard[n] = levels ? levels[n] || 0 : 0; }); },
    stop() { cancelAnimationFrame(next); },
  };
};
