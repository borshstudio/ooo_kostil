/* Orthographic projection of open rack bays and cargo from the current map. */
function renderRackScene(svg, stage, azimuth) {
  const size = 72;
  const angle = azimuth * Math.PI / 180;
  const cos = Math.cos(angle), sin = Math.sin(angle);
  const rotate = (x, y) => [x * cos - y * sin, x * sin + y * cos];
  const project = ([x, y, z]) => {
    const [u, v] = rotate(x, y);
    return [u * size, (v * .51 - z * .86) * size];
  };
  const depth = ([x, y, z]) => rotate(x, y)[1] * .86 + z * .51;
  const points = vertices => vertices.map(vertex =>
    project(vertex).map(value => value.toFixed(2)).join(',')).join(' ');
  const polygon = (vertices, style) => `<polygon points="${points(vertices)}" ${style}/>`;
  const sectors = [];
  let aisle = 0;
  let maxWidth = 0;
  for (const sector of stage.querySelectorAll('.sector')) {
    const bays = [];
    const rows = [...sector.querySelectorAll('.cells')];
    let width = 0, rowCount = 0;
    for (const row of rows) {
      // Live rows already follow API columns. Mock sectors may wrap a tile grid.
      const mockColumns = Number(row.style.gridTemplateColumns.match(/^repeat\((\d+)/)?.[1]);
      const columns = stage.classList.contains('live-map') ? row.children.length : mockColumns || row.children.length;
      if (!columns) continue;
      const rowStart = rowCount;
      Array.from(row.children).forEach((tile, index) => {
        if (tile.classList.contains('cell')) {
          bays.push({x:index % columns, y:aisle + (rowStart + Math.floor(index / columns)) * 1.65, tile});
        }
      });
      width = Math.max(width, columns);
      rowCount += Math.ceil(row.children.length / columns);
    }
    if (!bays.length) continue;
    const label = sector.querySelector('.sec-title :first-child')?.textContent.trim() || '';
    const end = aisle + (rowCount - 1) * 1.65 + 1;
    sectors.push({bays, label, width, start:aisle, end});
    aisle = end + 1.05;
    maxWidth = Math.max(maxWidth, width);
  }
  if (!sectors.length) {
    svg.replaceChildren();
    return;
  }
  const cornerPoints = [];
  for (const x of [-.5, maxWidth + .5]) {
    for (const y of [-.7, aisle - .35]) {
      for (const z of [0, 1.36]) cornerPoints.push(project([x, y, z]));
    }
  }
  // Keep the warehouse's world-space center fixed as the camera orbits.
  const [centerX, centerY] = project([maxWidth / 2, (aisle - 1.05) / 2, .5]);
  const width = Math.ceil(2 * (16 + Math.max(...cornerPoints.map(([x]) => Math.abs(x - centerX)))));
  const height = Math.ceil(2 * (16 + Math.max(...cornerPoints.map(([,y]) => Math.abs(y - centerY)))));
  const left = centerX - width / 2;
  const top = centerY - height / 2;
  svg.setAttribute('viewBox', `${left} ${top} ${width} ${height}`);
  svg.setAttribute('width', width);
  svg.setAttribute('height', height);

  const floor = sectors.map(s => {
    const label = project([.08, s.start - .35, 0]);
    return polygon([[-.23,s.start-.2,0],[s.width+.23,s.start-.2,0],
      [s.width+.23,s.end+.22,0],[-.23,s.end+.22,0]], 'class="rack-floor"') +
      `<text class="rack-zone-name" x="${label[0]}" y="${label[1]}">${esc(s.label)}</text>`;
  }).join('');

  function renderBay({x, y, tile}) {
    const faces = [];
    function part(l, t, b, r, f, h, kind) {
      const corners = [[l,t,b],[r,t,b],[r,f,b],[l,f,b],
        [l,t,h],[r,t,h],[r,f,h],[l,f,h]].map(([u,v,z]) => [x+u,y+v,z]);
      const sides = [
        [4,5,6,7, 'top'],
        sin >= 0 ? [1,2,6,5,'side'] : [0,3,7,4,'side'],
        cos >= 0 ? [2,3,7,6,'front'] : [0,1,5,4,'front'],
      ];
      for (const [a,b,c,d,face] of sides) {
        const vertices = [corners[a],corners[b],corners[c],corners[d]];
        faces.push({vertices, kind, face,
          depth:vertices.reduce((sum, vertex) => sum + depth(vertex), 0) / 4});
      }
    }

    part(.035,.12,.12,.965,.88,.18,'deck');
    for (const railY of [.08,.87]) {
      part(.015,railY,.105,.985,railY+.05,.17,'beam');
      part(.015,railY,1.02,.985,railY+.05,1.08,'beam');
    }
    for (const postX of [.025,.925]) {
      for (const postY of [.08,.86]) {
        part(postX,postY,0,postX+.055,postY+.06,1.12,'post');
      }
      part(postX,.09,1.025,postX+.055,.92,1.08,'beam');
    }
    if (!tile.classList.contains('e')) {
      part(.22,.24,.18,.77,.71,.64,'cargo');
      part(.46,.238,.634,.52,.711,.648,'tape');
    }
    faces.sort((a,b) => a.depth - b.depth);
    const front = cos >= 0 ? .92 : .08;
    const label = project([x+.5,y+front,.075]);
    const address = tile.getAttribute('aria-label') || tile.textContent.trim();
    const flags = ['e','sel','hot-cell','stock-match'].filter(name => tile.classList.contains(name));
    const strength = tile.style.getPropertyValue('--heat-strength');
    const data = Object.entries(tile.dataset).map(([name,value]) =>
      `data-${name.replace(/[A-Z]/g, c => '-' + c.toLowerCase())}="${esc(value)}"`).join(' ');
    return `<g class="cell rack-bay ${flags.join(' ')}" role="button" tabindex="0" ${data}
      aria-label="${esc(address)}" aria-pressed="${tile.classList.contains('sel')}"${strength ? ` style="--heat-strength:${esc(strength)}"` : ''}>
      <title>${esc(address)}</title>
      ${polygon([[x+.03,y+front,.105],[x+.97,y+front,.105],
        [x+.97,y+front,1.08],[x+.03,y+front,1.08]], 'class="rack-hit"')}
      ${faces.map(face => polygon(face.vertices, `class="rack-face rack-${face.kind} ${face.face}"`)).join('')}
      <rect class="rack-label" x="${label[0]-25}" y="${label[1]-7}" width="50" height="14" rx="4"/>
      <text class="rack-address" x="${label[0]}" y="${label[1]+.5}" dominant-baseline="middle" text-anchor="middle">${esc(tile.textContent.trim())}</text>
    </g>`;
  }

  const bays = sectors.flatMap(s => s.bays).sort((a,b) =>
    depth([a.x,a.y,0]) - depth([b.x,b.y,0]));
  svg.innerHTML = floor + bays.map(renderBay).join('');
}
