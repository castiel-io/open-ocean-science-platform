// A bounded, read-only HDF5 subset for numeric variables and Argo 3.1 casts.
// HDF5 format: https://support.hdfgroup.org/documentation/hdf5/latest/_f_m_t3.html
// NetCDF mapping: https://docs.unidata.ucar.edu/netcdf-c/current/file_format_specifications.html
// No plugin execution, external links, virtual datasets or filesystem access.
;(function () {
  'use strict'
  const MiB = 1048576, maxFile = 64 * MiB, maxValues = MiB
  const magic = [137, 72, 68, 70, 13, 10, 26, 10]
  const text = new TextDecoder('utf-8', { fatal: true })
  function check(ok, reason = '结构损坏或超出读取范围') {
    if (!ok) throw Error('HDF5 · ' + reason)
  }
  function signature(b) {
    for (let p = 0; p + 8 <= b.length; p = p ? 2 * p : 512)
      if (magic.every((v, i) => b[p + i] === v)) return p
    return -1
  }
  const detect = b => signature(b) >= 0
  const pad8 = n => Math.ceil(n / 8) * 8
  const product = xs => xs.reduce((n, x) => n * x, 1)

  // HDF5 metadata checksum. Treat the words as little-endian unsigned integers.
  function metadata(bytes) {
    const rot = (x, n) => (x << n) | (x >>> (32 - n))
    const word = i => bytes[i] | bytes[i + 1] << 8 | bytes[i + 2] << 16 | bytes[i + 3] << 24
    let a = (0xdeadbeef + bytes.length) | 0, b = a, c = a, i = 0
    while (i + 12 < bytes.length) {
      a += word(i); b += word(i + 4); c += word(i + 8)
      a = (a - c) ^ rot(c, 4); c += b
      b = (b - a) ^ rot(a, 6); a += c
      c = (c - b) ^ rot(b, 8); b += a
      a = (a - c) ^ rot(c, 16); c += b
      b = (b - a) ^ rot(a, 19); a += c
      c = (c - b) ^ rot(b, 4); b += a
      i += 12
    }
    // Typed-array reads beyond the tail contribute zeroes in the final words.
    if (i === bytes.length) return c >>> 0
    a += word(i); b += word(i + 4); c += word(i + 8)
    c = (c ^ b) - rot(b, 14)
    a = (a ^ c) - rot(c, 11)
    b = (b ^ a) - rot(a, 25)
    c = (c ^ b) - rot(b, 16)
    a = (a ^ c) - rot(c, 4)
    b = (b ^ a) - rot(a, 14)
    return ((c ^ b) - rot(b, 24)) >>> 0
  }

  // All offsets in object messages are relative to the superblock base.
  class Archive {
    constructor(bytes) {
      check(bytes instanceof Uint8Array && bytes.length <= maxFile, '文件上限为 64 MiB')
      const base = signature(bytes)
      check(base >= 0, '文件签名无效')
      this.b = new Uint8Array(bytes.buffer, bytes.byteOffset + base, bytes.length - base)
      this.view = new DataView(this.b.buffer, this.b.byteOffset, this.b.length)
      this.globals = new Map()
      this.objects = new Map()
      this.links = new Map()
      this.budget = maxFile
      this.compressedBudget = maxFile
      this.nodes = 0
      const v = this.b[8]
      check(v <= 3, '不支持此超块版本')
      const modern = v >= 2
      const p = modern ? 12 : v === 0 ? 24 : 28
      const q = modern ? 9 : 13
      check(this.b[q] === 8 && this.b[q + 1] === 8, '仅支持 64 位地址与长度')
      if (modern) {
        this.verify(0, 44)
        check(this.b[11] === 0, '请使用已关闭写入的文件')
      }
      check(this.uint(p) === base && this.uint(p + 16) === bytes.length, '文件长度与超块不一致')
      this.group(this.uint(p + (modern ? 24 : 40)), '', 0)
      check(this.links.size > 0, '未找到数据集')
    }
    range(p, n) {
      check(Number.isSafeInteger(p) && p >= 0 && Number.isSafeInteger(n) && n >= 0 && n <= this.b.length - p)
      return this.b.subarray(p, p + n)
    }
    uint(p, n = 8) {
      check(n > 0 && n <= 8 && p >= 0 && p + n <= this.b.length)
      if (n === 1) return this.b[p]
      if (n === 2) return this.view.getUint16(p, true)
      if (n === 4) return this.view.getUint32(p, true)
      let value = 0
      for (let i = n - 1; i >= 0; i--) value = value * 256 + this.b[p + i]
      if (!Number.isSafeInteger(value)) {
        check(this.range(p, n).every(x => x === 255), '地址或长度超过安全范围')
        return -1
      }
      return value
    }
    str(p, n) {
      check(n <= 65536, '文本字段过长')
      try { return text.decode(this.range(p, n)).replace(/\0+$/, '') }
      catch { throw Error('HDF5 · 文本不是有效 UTF-8') }
    }
    tag(p, s) { check(this.str(p, s.length) === s, '无法读取 ' + s + ' 元数据') }
    verify(start, end) {
      this.budget -= end - start
      check(this.budget >= 0 && metadata(this.range(start, end - start)) === this.uint(end, 4), '元数据校验失败')
    }
    visit() { check(++this.nodes <= 65536, '元数据过多') }

    messages(addr) {
      const b = this.b, modern = b[addr] !== 1
      let p = addr, width = 8, size
      if (modern) {
        this.tag(p, 'OHDR')
        const flags = b[p + 5]
        check(b[p + 4] === 2 && flags < 64)
        width = flags & 4 ? 6 : 4
        p += 6 + (flags & 32 ? 16 : 0) + (flags & 16 ? 4 : 0)
        const n = 1 << (flags & 3)
        size = this.uint(p, n)
        p += n
      } else {
        size = this.uint(p + 8, 4)
        p += 16
      }
      const queue = [[addr, p, p + size]], records = [], visited = new Set()
      for (const [start, offset, end] of queue) {
        check(queue.length <= 256 && !visited.has(start), '对象头延续块重复或过多')
        visited.add(start)
        this.range(offset, end - offset)
        if (modern) this.verify(start, end)
        for (p = offset; p + width <= end;) {
          this.visit()
          const id = this.uint(p, modern ? 1 : 2)
          const n = this.uint(p + (modern ? 1 : 2), 2)
          check(!(b[p + (modern ? 3 : 4)] & 2), '不支持共享对象头消息')
          p += width
          check(p + n <= end)
          if (id === 16) {
            check(n >= 16)
            const a = this.uint(p), z = this.uint(p + 8)
            if (modern) this.tag(a, 'OCHK')
            queue.push([a, a + (modern ? 4 : 0), a + z - (modern ? 4 : 0)])
          } else if (id) records.push({ id, p, end: p + n })
          p += n
        }
      }
      return records
    }

    // Version 2 B-trees hold both dense metadata and newer chunk indexes.
    tree2(addr, type, callback) {
      this.tag(addr, 'BTHD')
      const b = this.b
      check(b[addr + 4] === 0 && b[addr + 5] === type, '索引类型不受支持')
      this.verify(addr, addr + 34)
      const bytes = this.uint(addr + 6, 4), width = this.uint(addr + 10, 2)
      const depth = this.uint(addr + 12, 2), total = this.uint(addr + 26)
      check(width && bytes <= MiB && depth <= 4 && total <= 16384)
      if (!total) return
      const capacity = [Math.floor((bytes - 10) / width)]
      const size = n => Math.max(1, Math.ceil(Math.log2(n + 1) / 8))
      const unit = size(capacity[0]), steps = [0]
      for (let i = 1; i <= depth; i++) {
        const step = 8 + unit + (i > 1 ? size(capacity[i - 1]) : 0)
        const count = Math.floor((bytes - 10 - step) / (width + step))
        capacity.push(count + (count + 1) * capacity[i - 1])
        steps.push(step)
      }
      let seen = 0
      const visit = (p, n, level) => {
        this.visit()
        this.tag(p, level ? 'BTIN' : 'BTLF')
        check(b[p + 4] === 0 && b[p + 5] === type && n > 0 && (seen += n) <= total)
        const child = p + 6 + n * width
        const end = child + (n + 1) * steps[level]
        check(end + 4 - p <= bytes)
        this.verify(p, end)
        for (let i = 0; i < n; i++) callback(p + 6 + i * width, width)
        if (level) for (let i = 0, q = child; i <= n; i++, q += steps[level])
          visit(this.uint(q), this.uint(q + 8, unit), level - 1)
      }
      visit(this.uint(addr + 16), this.uint(addr + 24, 2), depth)
      check(seen === total)
    }

    dense(msg, attribute, callback) {
      const b = this.b, { p, end } = msg
      const base = p + 2 + (b[p + 1] & 1 ? (attribute ? 2 : 8) : 0)
      check(b[p] === 0 && base + 16 <= end)
      const heap = this.uint(base), index = this.uint(base + 8)
      if (heap === -1 && index === -1) return
      this.tag(heap, 'FRHP')
      check(b[heap + 4] === 0 && this.uint(heap + 7, 2) === 0, '不支持过滤的元数据堆')
      this.verify(heap, heap + 142)
      const idSize = this.uint(heap + 5, 2), width = this.uint(heap + 110, 2)
      const start = this.uint(heap + 112), max = this.uint(heap + 120)
      const offSize = Math.ceil(this.uint(heap + 128, 2) / 8)
      const root = this.uint(heap + 132), rows = this.uint(heap + 140, 2)
      check(width > 0 && width <= 256 && rows <= 32 && offSize >= 1 && offSize <= 7 && start > 0 && start <= max && max <= MiB)
      const blocks = [], prefix = 13 + offSize, checksum = !!(b[heap + 9] & 2)
      const add = (pos, a, n) => {
        if (a < 0) return
        this.tag(a, 'FHDB')
        check(this.uint(a + 5) === heap && this.uint(a + 13, offSize) === pos)
        this.budget -= n
        check(this.budget >= 0)
        if (checksum) {
          const data = this.range(a, n).slice()
          data.fill(0, prefix, prefix + 4)
          check(metadata(data) === this.uint(a + prefix, 4), '密集数据块校验失败')
        }
        blocks.push({ pos, a, n })
      }
      if (!rows) add(0, root, start)
      else {
        this.tag(root, 'FHIB')
        check(this.uint(root + 5) === heap && this.uint(root + 13, offSize) === 0)
        this.verify(root, root + prefix + rows * width * 8)
        let pos = 0
        for (let row = 0; row < rows; row++) {
          const n = start * 2 ** Math.max(0, row - 1)
          for (let i = 0; i < width; i++, pos += n) {
            const child = this.uint(root + prefix + 8 * (width * row + i))
            if (child !== -1) {
              check(n <= max, '不支持多层间接元数据堆')
              add(pos, child, n)
            }
          }
        }
      }
      this.tree2(index, attribute ? 8 : 5, (record, n) => {
        const id = record + (attribute ? 0 : 4)
        check(n === idSize + (attribute ? 9 : 4) && b[id] === 0, '不支持非托管堆对象')
        const offset = this.uint(id + 1, offSize)
        const length = this.uint(id + 1 + offSize, idSize - 1 - offSize)
        const block = blocks.find(k => k.pos <= offset && offset + length <= k.pos + k.n)
        check(block && offset >= block.pos + prefix + (checksum ? 4 : 0))
        const entry = block.a + offset - block.pos
        callback({ p: entry, end: entry + length })
      })
    }

    oldGroup({ p, end }, link) {
      check(p + 16 <= end)
      const heap = this.uint(p + 8)
      this.tag(heap, 'HEAP')
      const data = this.range(this.uint(heap + 24), this.uint(heap + 8))
      const visit = (addr, depth) => {
        this.visit()
        check(depth < 6)
        this.tag(addr, 'TREE')
        check(this.b[addr + 4] === 0)
        const n = this.uint(addr + 6, 2)
        for (let i = 0; i < n; i++) {
          const node = this.uint(addr + 32 + i * 16)
          if (this.b[addr + 5]) visit(node, depth + 1)
          else {
            this.tag(node, 'SNOD')
            const entries = this.uint(node + 6, 2)
            for (let j = 0; j < entries; j++) {
              const record = node + 8 + j * 40
              this.visit()
              const start = this.uint(record)
              const stop = start + data.subarray(start, start + 257).indexOf(0)
              check(this.uint(record + 16, 4) <= 1 && start >= 0 && stop > start && stop - start <= 256)
              link(text.decode(data.subarray(start, stop)), this.uint(record + 8))
            }
          }
        }
      }
      visit(this.uint(p), 0)
    }
    group(addr, prefix, depth) {
      check(depth <= 8 && !this.objects.has(addr) && this.objects.size < 512, '组嵌套过深、硬链接重复或数据集过多')
      const msgs = this.messages(addr)
      const fields = new Map()
      for (const m of msgs) if ([1, 3, 5, 7, 8, 11, 21].includes(m.id)) {
        check(!fields.has(m.id), '对象字段重复')
        fields.set(m.id, m)
      }
      const item = { addr, name: prefix, fields, msgs }
      this.objects.set(addr, item)
      if (fields.has(1) && fields.has(3)) {
        check(prefix && fields.has(8) && !this.links.has(prefix))
        this.links.set(prefix, item)
        return
      }
      const names = new Set()
      const add = (name, address) => {
        check(name && !names.has(name) && !/[\x00-\x1f/]/.test(name))
        names.add(name)
        this.group(address, prefix ? prefix + '/' + name : name, depth + 1)
      }
      const link = ({ p, end }) => {
        const flags = this.b[p + 1]
        let a = p + 2
        check(this.b[p] === 1 && flags < 32 && (!(flags & 8) || this.b[a++] === 0), '不支持软链接或外部链接')
        if (flags & 4) a += 8
        if (flags & 16) a++
        const width = 1 << (flags & 3), n = this.uint(a, width)
        a += width
        check(n > 0 && n <= 256 && a + n + 8 <= end)
        add(this.str(a, n), this.uint(a + n))
      }
      for (const m of msgs) {
        if (m.id === 6) link(m)
        if (m.id === 2) this.dense(m, false, link)
        if (m.id === 17) this.oldGroup(m, add)
      }
    }
    shape({ p, end }) {
      const v = this.b[p], rank = this.b[p + 1]
      const q = p + (v === 1 ? 8 : 4)
      check((v === 1 || v === 2) && rank <= 16 && q + rank * 8 <= end && (v !== 2 || this.b[p + 3] <= 1),
        '不支持此数据空间')
      return Array.from({ length: rank }, (_, i) => this.uint(q + i * 8))
    }
    type(p, end) {
      check(p + 8 <= end)
      const cls = this.b[p] & 15, flags = this.uint(p + 1, 3), width = this.uint(p + 4, 4)
      const little = !(flags & 1), signed = !!(flags & 8)
      const kind = cls === 3 ? 'char' : cls === 9 && (flags & 15) === 1 ? 'string'
        : cls === 0 ? signed ? 'int' : 'uint' : cls === 1 ? 'float' : 'other'
      if (cls === 0 || cls === 1) {
        check(p + 12 <= end && [1, 2, 4, 8].includes(width) && this.uint(p + 8, 2) === 0 &&
          this.uint(p + 10, 2) === width * 8 && !(flags & 6), '仅支持整字节数值类型')
        if (cls === 1) {
          const fp = width === 4 ? [23, 8, 0, 23, 127] : [52, 11, 0, 52, 1023]
          check(width >= 4 && p + 20 <= end && (flags >> 8) === width * 8 - 1 &&
            fp.every((x, i) => this.uint(p + 12 + i, i === 4 ? 4 : 1) === x), '仅支持 IEEE 浮点数')
        }
      }
      return { kind, width, little, cls, flags }
    }
    global(p, length) {
      const addr = this.uint(p + 4), id = this.uint(p + 12, 4)
      if (!this.globals.has(addr)) {
        this.tag(addr, 'GCOL')
        const size = this.uint(addr + 8)
        const objects = new Map()
        this.range(addr, size)
        for (let q = addr + 16; q + 16 <= addr + size;) {
          this.visit()
          const i = this.uint(q, 2), n = this.uint(q + 8)
          if (!i) break
          check(n >= 0 && q + 16 + n <= addr + size && !objects.has(i))
          objects.set(i, [q + 16, n])
          q += 16 + pad8(n)
        }
        this.globals.set(addr, objects)
      }
      const pair = this.globals.get(addr).get(id)
      check(pair && pair[1] === length, '属性引用无效')
      return pair[0]
    }
    attributes(item) {
      if (item.attrs) return item.attrs
      const map = new Map()
      const parse = ({ p, end }) => {
        const v = this.b[p], nameLen = this.uint(p + 2, 2), typeLen = this.uint(p + 4, 2)
        const spaceLen = this.uint(p + 6, 2), start = p + (v === 3 ? 9 : 8)
        const size = n => v === 1 ? pad8(n) : n
        const t = start + size(nameLen), s = t + size(typeLen), data = s + size(spaceLen)
        check(v >= 1 && v <= 3 && data <= end && nameLen > 0 && nameLen <= 512)
        const key = this.str(start, nameLen)
        if (!['CLASS', 'NAME', 'DIMENSION_LIST', '_Netcdf4Dimid', '_Netcdf4Coordinates', 'units',
          '_FillValue', 'missing_value', 'valid_range', 'valid_min', 'valid_max', 'scale_factor',
          'add_offset', 'long_name', '_Unsigned'].includes(key)) return
        check(!map.has(key) && this.b[p + 1] === 0, '属性重复或共享')
        const type = this.type(t, t + typeLen)
        const count = product(this.shape({ p: s, end: s + spaceLen }))
        check(count > 0 && count <= 128 && type.width > 0 && data + count * type.width <= end, '不支持此属性长度')
        let value
        if (key === 'DIMENSION_LIST') {
          check(type.cls === 9 && type.width === 16 && typeLen >= 16 && (this.b[t + 8] & 15) === 7)
          value = Array.from({ length: count }, (_, i) => {
            const q = data + 16 * i
            check(this.uint(q, 4) === 1, '每个维度须引用一个维度标尺')
            return this.uint(this.global(q, 8))
          })
        } else if (type.kind === 'char') {
          value = this.str(data, type.width * count)
        } else if (type.kind === 'string') {
          check(count === 1 && type.width === 16)
          const n = this.uint(data, 4)
          value = n ? this.str(this.global(data, n), n) : ''
        } else value = numbers(this.range(data, type.width * count), type)
        map.set(key, { value, type })
      }
      for (const m of item.msgs) {
        if (m.id === 12) parse(m)
        if (m.id === 21) this.dense(m, true, parse)
      }
      item.attrs = map
      return map
    }
    axes(item, dims, required) {
      const attrs = this.attributes(item), refs = attrs.get('DIMENSION_LIST')?.value
      let links
      if (refs) links = refs.map(r => this.objects.get(r))
      else if (attrs.has('_Netcdf4Coordinates')) {
        const ids = new Map()
        for (const obj of this.links.values()) {
          const a = this.attributes(obj)
          const key = a.get('_Netcdf4Dimid')?.value[0]
          if (key != null && a.get('CLASS')?.value === 'DIMENSION_SCALE') {
            check(!ids.has(key))
            ids.set(key, obj)
          }
        }
        links = attrs.get('_Netcdf4Coordinates').value.map(v => ids.get(v))
      }
      if (links) {
        check(links.length === dims.length, '维度引用数量不匹配')
        return links.map((o, i) => {
          check(o && this.attributes(o).get('CLASS')?.value === 'DIMENSION_SCALE', '维度引用无效')
          const extent = this.shape(o.fields.get(1))
          check(extent.length === 1 && (extent[0] === dims[i] || (!extent[0] && !required)), '维度长度不匹配')
          return o.name
        })
      }
      check(!required, 'Argo 数据缺少维度标尺')
      return dims.map((_, i) => dims.length === 1 ? item.name : 'dim' + i)
    }

    filters(m) {
      if (!m) return []
      const v = this.b[m.p], count = this.b[m.p + 1]
      let p = m.p + (v === 1 ? 8 : 2)
      check((v === 1 || v === 2) && count <= 6, '过滤器管线不受支持')
      return Array.from({ length: count }, () => {
        const id = this.uint(p, 2)
        p += 2
        let name = 0
        if (v === 1 || id >= 256) { name = this.uint(p, 2); p += 2 }
        const n = this.uint(p + 2, 2)
        p += 4 + name
        const size = n ? this.uint(p, 4) : 0
        p += 4 * (n + (v === 1 ? n % 2 : 0))
        check(p <= m.end)
        return { id, size }
      })
    }
    chunks(m, shape, width, filters) {
      const v = this.b[m.p], b = this.b, rank = shape.length
      const rows = [], seen = new Set()
      const old = v === 3
      const step = old ? 4 : b[m.p + 4]
      const base = m.p + (old ? 11 : 5)
      check(b[m.p + (old ? 2 : 3)] === rank + 1 && step <= 8 && base + step * (rank + 1) <= m.end)
      const dims = Array.from({ length: rank }, (_, i) => this.uint(base + step * i, step))
      const raw = product(dims) * width
      check(this.uint(base + rank * step, step) === width && dims.every(n => n > 0) && raw <= 16 * MiB,
        '单个解压块上限为 16 MiB')
      const grid = dims.map((d, i) => Math.ceil(shape[i] / d))
      const total = product(grid)
      check(total > 0 && total <= 8192 && total * raw <= maxFile, '分块数或解压总量超限')
      this.budget -= raw * total
      check(this.budget >= 0, '文件解压总量超限')
      const offset = index => {
        const start = []
        for (let i = rank - 1; i >= 0; i--) {
          start[i] = (index % grid[i]) * dims[i]
          index = Math.floor(index / grid[i])
        }
        return start
      }
      const add = (start, addr, size, mask) => {
        if (addr === -1) return
        check(start.every((x, i) => x >= 0 && x < shape[i] && x % dims[i] === 0))
        const key = start.join(',')
        check(!seen.has(key) && rows.length < total && size > 0 && size <= 16 * MiB && mask < 2 ** filters.length,
          '分块偏移、大小或过滤器掩码无效')
        this.compressedBudget -= size
        check(this.compressedBudget >= 0, '累计读取的分块数据超过 64 MiB')
        seen.add(key)
        rows.push({ start, data: this.range(addr, size), mask })
      }
      if (old) {
        const tree = (node, depth) => {
          this.visit()
          check(depth <= 8)
          this.tag(node, 'TREE')
          check(b[node + 4] === 1)
          const n = this.uint(node + 6, 2)
          check(n <= 4096)
          for (let i = 0, p = node + 24; i < n; i++, p += 24 + rank * 8) {
            const addr = this.uint(p + 16 + rank * 8)
            if (b[node + 5]) tree(addr, depth + 1)
            else {
              const start = shape.map((_, j) => this.uint(p + 8 + j * 8))
              check(this.uint(p + 8 + rank * 8) === 0)
              add(start, addr, this.uint(p, 4), this.uint(p + 4, 4))
            }
          }
        }
        const node = this.uint(m.p + 3)
        if (node !== -1) tree(node, 0)
      } else {
        const flags = b[m.p + 2], p = base + step * (rank + 1), kind = b[p]
        const meta = [0, flags & 2 ? 12 : 0, 0, 1, 5, 6][kind]
        check(meta !== undefined && p + 1 + meta + 8 <= m.end && !(flags & 1),
          '分块布局不受支持')
        const addr = this.uint(p + 1 + meta)
        if (addr !== -1) {
          if (kind === 1) {
            check(total === 1)
            add(offset(0), addr, meta ? this.uint(p + 1) : raw, meta ? this.uint(p + 9, 4) : 0)
          } else if (kind === 2) {
            check(!filters.length)
            for (let i = 0; i < total; i++) add(offset(i), addr + i * raw, raw, 0)
          } else if (kind === 3) {
            this.tag(addr, 'FAHD')
            this.verify(addr, addr + 28)
            const n = this.uint(addr + 12), record = b[addr + 6], block = this.uint(addr + 20)
            check(n === total && b[addr + 5] === Number(!!filters.length) && n <= 2 ** b[addr + 7],
              '不支持分页固定数组')
            if (block !== -1) {
              this.tag(block, 'FADB')
              check(this.uint(block + 6) === addr && (filters.length ? record >= 13 && record <= 20 : record === 8))
              this.verify(block, block + 14 + n * record)
              for (let i = 0, q = block + 14; i < n; i++, q += record) add(offset(i), this.uint(q),
                filters.length ? this.uint(q + 8, record - 12) : raw, filters.length ? this.uint(q + record - 4, 4) : 0)
            }
          } else if (kind === 5) {
            this.tree2(addr, filters.length ? 11 : 10, (q, n) => {
              const base = q + n - rank * 8
              const start = dims.map((d, i) => d * this.uint(base + i * 8))
              add(start, this.uint(q), filters.length ? this.uint(q + 8, base - q - 12) : raw,
                filters.length ? this.uint(base - 4, 4) : 0)
            })
          } else check(false, '不支持此分块索引')
        }
      }
      return { rows, dims, raw, total }
    }
    fill(item, type) {
      const msg = item.fields.get(5)
      if (!msg) return null
      const { p, end } = msg, v = this.b[p]
      const a = v === 3 ? p + 2 : p + 4
      if (v === 3 ? !(this.b[p + 1] & 32) : !this.b[p + 3]) return null
      if (a + 4 > end || this.uint(a, 4) !== type.width) return null
      check(a + 4 + type.width <= end)
      return this.range(a + 4, type.width)
    }
    async dataset(item) {
      const shape = this.shape(item.fields.get(1))
      const dt = item.fields.get(3), type = this.type(dt.p, dt.end)
      const n = product(shape), width = type.width, len = n * width
      check(['float', 'char', 'int', 'uint'].includes(type.kind) && width <= 8, '仅支持数值与定长单字符')
      check(shape.every(x => x > 0) && n <= maxValues && len > 0, '变量为空或超过 1,048,576 个元素')
      const m = item.fields.get(8), { p, end } = m, v = this.b[p], mode = this.b[p + 1]
      check(!item.fields.has(7) && (v === 3 || v === 4) && mode <= 2, '不支持外部、虚拟或旧式数据布局')
      const filters = this.filters(item.fields.get(11))
      check(mode === 2 || !filters.length)
      const fill = this.fill(item, type)
      const desc = { type, shape, fill }
      let chunks
      if (mode === 0) {
        check(p + 4 + len <= end && this.uint(p + 2, 2) === len)
        return { ...desc, data: this.range(p + 4, len) }
      } else if (mode === 1) {
        check(p + 18 <= end && this.uint(p + 10) === len)
        const addr = this.uint(p + 2)
        if (addr !== -1) return { ...desc, data: this.range(addr, len) }
      } else {
        check(shape.length > 0)
        chunks = this.chunks(m, shape, width, filters)
      }

      const data = new Uint8Array(len)
      if (!chunks || chunks.rows.length < chunks.total) {
        check(fill, '稀疏分块缺少明确的填充值')
        for (let i = 0; i < len; i += width) data.set(fill, i)
      }
      if (chunks) {
        const { dims, rows, raw } = chunks
        for (const row of rows) {
          const input = await undoFilters(row, filters, raw, width)
          const limit = shape.map((x, i) => Math.min(dims[i], x - row.start[i]))
          const copy = (axis, src, dest) => {
            const a = row.start[axis]
            if (axis === dims.length - 1) {
              const offset = src * dims[axis] * width
              data.set(input.subarray(offset, offset + limit[axis] * width), (dest * shape[axis] + a) * width)
            } else for (let i = 0; i < limit[axis]; i++) copy(axis + 1, src * dims[axis] + i, dest * shape[axis] + a + i)
          }
          copy(0, 0, 0)
        }
      }
      return { ...desc, data }
    }
  }

  async function undoFilters(row, filters, expected, width) {
    let data = row.data
    for (let i = filters.length - 1; i >= 0; i--) {
      if (row.mask & (1 << i)) continue
      const { id, size } = filters[i]
      if (id === 1) {
        const stream = new Blob([data]).stream().pipeThrough(new DecompressionStream('deflate'))
        const reader = stream.getReader(), buffer = new Uint8Array(expected + 4 * i)
        let at = 0
        try {
          for (;;) {
            const { done, value } = await reader.read()
            if (done) break
            if (at + value.length > buffer.length) {
              await reader.cancel()
              check(false)
            }
            buffer.set(value, at)
            at += value.length
          }
        } catch { throw Error('HDF5 · Deflate 数据损坏或解压超限') }
        data = buffer.subarray(0, at)
      } else if (id === 2) {
        check(size === width && data.length === expected, 'Shuffle 字节宽度无效')
        const out = new Uint8Array(data.length), n = data.length / width
        for (let j = 0; j < width; j++) for (let k = 0; k < n; k++) out[k * width + j] = data[j * n + k]
        data = out
      } else if (id === 3) {
        const n = data.length - 4
        check(n >= 0)
        let a = 0, b = 0
        for (let j = 0; j < n; j += 2) {
          // End-around carry keeps 0xffff distinct from a zero checksum.
          a += (data[j] << 8) + (j + 1 < n ? data[j + 1] : 0)
          a = (a & 0xffff) + (a >>> 16)
          b += a
          b = (b & 0xffff) + (b >>> 16)
        }
        check(new DataView(data.buffer, data.byteOffset + n, 4).getUint32(0, true) === b * 65536 + a,
          'Fletcher32 分块校验失败')
        data = data.subarray(0, n)
      } else check(false, '不支持编号 ' + id + ' 的过滤器')
    }
    check(data.length === expected, '分块长度不符')
    return data
  }

  function numbers(data, type) {
    const { kind, width, little } = type, view = new DataView(data.buffer, data.byteOffset, data.length)
    check(['float', 'int', 'uint'].includes(kind))
    const method = 'get' + (kind === 'float' ? 'Float' : (width === 8 ? 'Big' : '') + (kind === 'int' ? 'Int' : 'Uint')) + width * 8
    return Array.from({ length: data.length / width }, (_, i) => {
      const v = Number(view[method](i * width, little))
      check(kind === 'float' || Number.isSafeInteger(v), '64 位整数超出 JavaScript 安全范围')
      return v
    })
  }

  function transform(from, to) {
    const family = {
      K: ['t', 1, 0], kelvin: ['t', 1, 0], degrees_Kelvin: ['t', 1, 0],
      degree_Celsius: ['t', 1, 273.15], degrees_Celsius: ['t', 1, 273.15], degC: ['t', 1, 273.15],
      Celsius: ['t', 1, 273.15], '°C': ['t', 1, 273.15],
      dbar: ['p', 1e4, 0], decibar: ['p', 1e4, 0], Pa: ['p', 1, 0],
      m: ['l', 1, 0], km: ['l', 1000, 0],
    }
    if (from === to) return x => x
    const a = family[from], b = family[to]
    check(Array.isArray(a) && Array.isArray(b) && a[0] === b[0], '不支持此单位转换')
    if (a[1] === b[1] && a[2] === b[2]) return x => x
    return x => (x * a[1] + a[2] - b[2]) / b[1]
  }
  async function variable(bytes, name = '', unit = '') {
    const ar = new Archive(bytes)
    const candidates = []
    for (const item of ar.links.values()) {
      const ds = item.fields.get(1), dt = item.fields.get(3)
      if (![0, 1].includes(ar.b[dt.p] & 15) || ar.b[ds.p + 1] > 16) continue
      const shape = ar.shape(ds)
      const length = product(shape)
      if (!shape.every(v => v > 0) || length > maxValues) continue
      // Exclude netCDF's empty placeholder dimension scales.
      if (shape.length === 1 && ar.attributes(item).get('NAME')?.value?.toString().startsWith('This is a netCDF dimension')) continue
      candidates.push({ item, length, rank: shape.length })
    }
    candidates.sort((a, b) => Number(b.rank > 1) - Number(a.rank > 1) || b.length - a.length)
    const variables = candidates.map(q => q.item.name)
    name = name.replace(/^\//, '')
    if (!name) {
      // Prefer a compatible pipeline before decoding. An explicit name, a
      // broken checksum or corrupt data must never silently switch variables.
      const first = candidates.find(({ item }) =>
        ar.filters(item.fields.get(11)).every(({ id }) => id === 1 || id === 2 || id === 3))
      name = first?.item.name ?? variables[0]
    }
    const item = ar.links.get(name)
    check(item, '未找到数值变量' + (variables.length ? '。可选 ' + variables.slice(0, 8).join('、') : ''))
    const { shape: originalShape, data, type, fill } = await ar.dataset(item)
    const originalAxes = ar.axes(item, originalShape, false)
    const attrs = ar.attributes(item)
    const numeric = (key, count, fallback) => {
      const a = attrs.get(key)
      if (!a) return fallback
      check(Array.isArray(a.value) && a.value.length === count && a.value.every(Number.isFinite),
        '属性 ' + key + ' 无效')
      return count === 1 ? a.value[0] : a.value
    }
    const unitsValue = attrs.get('units')?.value ?? ''
    check(typeof unitsValue === 'string', '单位属性无效')
    const source_units = unitsValue.trim(), units = unit || source_units
    const convert = transform(source_units, units)
    const scale_factor = numeric('scale_factor', 1, 1), add_offset = numeric('add_offset', 1, 0)
    check(scale_factor !== 0, '比例系数不可为零')
    const unsigned = String(attrs.get('_Unsigned')?.value ?? 'false').trim().toLowerCase()
    check(['false', 'true'].includes(unsigned) && (unsigned !== 'true' || ['uint', 'int'].includes(type.kind)),
      '_Unsigned 不适用于此数据类型')
    const raw = x => {
      if (unsigned !== 'true' || x >= 0) return x
      const u = x + 2 ** (type.width * 8)
      check(Number.isSafeInteger(u), '无符号整数超出安全范围')
      return u
    }
    const missingValues = new Set()
    for (const key of ['_FillValue', 'missing_value']) {
      const a = attrs.get(key)
      if (!a) continue
      check(Array.isArray(a.value) && (key !== '_FillValue' || a.value.length === 1), '缺测标记无效')
      for (const x of a.value) missingValues.add(raw(x))
    }
    if (!attrs.has('_FillValue') && fill) missingValues.add(raw(numbers(fill, type)[0]))
    check(!(attrs.has('valid_range') && (attrs.has('valid_min') || attrs.has('valid_max'))), '取值范围冲突')
    const range = numeric('valid_range', 2, [numeric('valid_min', 1, -Infinity), numeric('valid_max', 1, Infinity)])
    const [lo, hi] = range.map(x => Number.isFinite(x) ? raw(x) : x)
    check(lo <= hi, '取值范围无效')
    const values = numbers(data, type)
    let missing = 0
    for (let i = 0; i < values.length; i++) {
      const x = raw(values[i])
      if (!Number.isFinite(x) || missingValues.has(x) || x < lo || x > hi) {
        missing++
        values[i] = null
      } else {
        const v = convert(x * scale_factor + add_offset)
        check(Number.isFinite(v), '数值转换溢出')
        values[i] = v
      }
    }
    let shape = originalShape, axes = originalAxes
    if (!shape.length) { shape = [1]; axes = ['scalar'] }
    if (shape.length > 2) {
      shape = [values.length / shape.at(-1), shape.at(-1)]
      axes = [originalAxes.slice(0, -1).join(' × '), originalAxes.at(-1)]
    }
    return {
      kind: 'variable', format: 'HDF5', name, variables, shape, axes, originalShape, originalAxes,
      size_bytes: bytes.length, source_units, units, scale_factor, add_offset, missing, values,
    }
  }

  // Only the fields consumed by argo/profile.mbt are projected. The original
  // variable types, dimension-scale references, units and QC flags are required.
  // The classic reader is still responsible for validating the Argo schema.
  function classicType(type) {
    if (type.kind === 'char' && type.width === 1) return 2
    if (type.kind === 'int' && type.width === 4) return 4
    if (type.kind === 'float') return type.width === 4 ? 5 : 6
    check(false, 'Argo 核心字段的数据类型不受支持')
  }
  function bigEndian(data, type) {
    const w = type.width
    if (!type.little || w === 1) return data
    const bytes = new Uint8Array(data.length)
    for (let i = 0; i < bytes.length; i += w)
      for (let j = 0; j < w; j++) bytes[i + j] = data[i + w - j - 1]
    return bytes
  }
  async function argo(file, optical = false) {
    const head = new Uint8Array(await file.slice(0, 8).arrayBuffer())
    if (head[0] === 67 && head[1] === 68 && head[2] === 70) return file
    check(file.size <= maxFile, '单文件上限为 64 MiB')
    const bytes = new Uint8Array(await file.arrayBuffer())
    if (!detect(bytes)) return file
    const ar = new Archive(bytes)
    const oxygen = ar.links.has('PARAMETER_DATA_MODE') && ar.links.has('DOXY_ADJUSTED') && !ar.links.has('DATA_MODE')
    const required = [
      'DATA_TYPE', 'FORMAT_VERSION', 'REFERENCE_DATE_TIME', 'PLATFORM_NUMBER',
      'CYCLE_NUMBER', 'DIRECTION',
      ...(optical ? ['STATION_PARAMETERS', 'PARAMETER_DATA_MODE',
        ...['DOWNWELLING_PAR', ...(ar.links.has('CHLA_ADJUSTED') ? ['CHLA'] : [])]
          .flatMap(k => ['', '_QC', '_dPRES', '_ADJUSTED', '_ADJUSTED_QC', '_ADJUSTED_ERROR'].map(s => k + s))]
        : oxygen ? ['STATION_PARAMETERS', 'PARAMETER_DATA_MODE', 'DOXY', 'DOXY_QC', 'DOXY_dPRES',
        'DOXY_ADJUSTED', 'DOXY_ADJUSTED_QC', 'DOXY_ADJUSTED_ERROR'] : ['VERTICAL_SAMPLING_SCHEME', 'DATA_MODE']),
      ...(!optical && oxygen && ar.links.has('CHLA_ADJUSTED') ? ['CHLA', 'CHLA_QC', 'CHLA_dPRES',
        'CHLA_ADJUSTED', 'CHLA_ADJUSTED_QC', 'CHLA_ADJUSTED_ERROR'] : []),
      'LATITUDE', 'LONGITUDE', 'JULD', 'JULD_QC', 'POSITION_QC',
      ...(optical ? ['PRES'] : ['PRES', 'TEMP', 'PSAL']).flatMap(key => ['', '_QC', '_ERROR'].map(s => key + '_ADJUSTED' + s)),
    ]
    const dims = new Map(), fields = []
    let bytesUsed = 0
    for (const name of required) {
      const item = ar.links.get(name)
      check(item, '缺少 Argo 核心字段 ' + name + '。普通数组请使用 NetCDF 变量读取。')
      const attrs = ar.attributes(item)
      for (const key of ['_Unsigned', 'scale_factor', 'add_offset', 'missing_value'])
        check(!attrs.has(key), name + ' 含有当前 Argo 质控不支持的 ' + key)
      const { shape, type, data } = await ar.dataset(item)
      const kind = classicType(type)
      const axes = ar.axes(item, shape, true)
      for (let i = 0; i < axes.length; i++) {
        const axis = axes[i]
        check(/^[A-Za-z0-9_]+$/.test(axis) && (!dims.has(axis) || dims.get(axis) === shape[i]), 'Argo 维度无效')
        dims.set(axis, shape[i])
      }
      const fill = attrs.get('_FillValue')
      check(fill && classicType(fill.type) === kind, name + ' 缺少同类型填充值')
      const attr = []
      if (kind === 2) {
        check(fill.value === ' ', name + ' 的字符填充值应为空格')
        attr.push(['_FillValue', 2, new Uint8Array([32])])
      } else {
        check(fill.value.length === 1)
        const tmp = new Uint8Array(type.width), view = new DataView(tmp.buffer)
        const setter = kind === 4 ? 'setInt32' : kind === 5 ? 'setFloat32' : 'setFloat64'
        view[setter](0, fill.value[0], false)
        attr.push(['_FillValue', kind, tmp])
      }
      for (const key of ['units', 'long_name']) if (attrs.has(key)) {
        const s = attrs.get(key).value
        check(typeof s === 'string' && s.length <= 512)
        attr.push([key, 2, new TextEncoder().encode(s)])
      }
      bytesUsed += Math.ceil(data.length / 4) * 4
      check(bytesUsed <= 16 * MiB, '投影后的 Argo 核心字段超过 16 MiB')
      fields.push({ name, axes, kind, attr, data: bigEndian(data, type) })
    }
    const header = [67, 68, 70, 1]
    const put = n => header.push(n >>> 24, (n >>> 16) & 255, (n >>> 8) & 255, n & 255)
    const blob = data => { header.push(...data); while (header.length % 4) header.push(0) }
    const label = str => { const s = new TextEncoder().encode(str); put(s.length); blob(s) }
    put(0); put(10); put(dims.size)
    for (const [name, n] of dims) { label(name); put(n) }
    put(0); put(0); put(11); put(fields.length)
    const keys = [...dims.keys()]
    for (const f of fields) {
      label(f.name); put(f.axes.length)
      for (const axis of f.axes) put(keys.indexOf(axis))
      put(12); put(f.attr.length)
      for (const [key, kind, value] of f.attr) {
        label(key); put(kind); put(kind === 2 ? value.length : 1); blob(value)
      }
      put(f.kind); put(Math.ceil(f.data.length / 4) * 4)
      f.pos = header.length
      put(0)
    }
    check(header.length + bytesUsed <= 16 * MiB)
    const out = new Uint8Array(header.length + bytesUsed), view = new DataView(out.buffer)
    out.set(header)
    let at = header.length
    for (const f of fields) {
      view.setUint32(f.pos, at, false)
      out.set(f.data, at)
      at += Math.ceil(f.data.length / 4) * 4
    }
    return new File([out], file.name, { type: 'application/x-netcdf', lastModified: file.lastModified })
  }
  globalThis.TethysHDF = Object.freeze({ detect, variable, argo })
})()
