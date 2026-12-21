import Accelerate
import Foundation

/// Sentence Transformers all-MiniLM-L6-v2, see Language/NOTICE.txt.
/// Read the vocabulary table in place and expand only the six small encoder layers.
/// Run this on the analysis actor once per song. No decoding, tools or network.
struct MiniLM {
  private struct Reader {
    let data: Data
    var offset = 8
    func row(at start: Int, width: Int = 384) -> [Float] {
      data.withUnsafeBytes { bytes in
        let scale = bytes.loadUnaligned(fromByteOffset: start, as: Float.self)
        let p = bytes.baseAddress!.advanced(by: start + 4).assumingMemoryBound(to: Int8.self)
        return (0..<width).map { Float(p[$0]) * scale }
      }
    }
    mutating func floats(_ count: Int) -> [Float] {
      defer { offset += count * 4 }
      return data.withUnsafeBytes { bytes in
        Array(
          UnsafeBufferPointer(
            start: bytes.baseAddress!.advanced(by: offset).assumingMemoryBound(to: Float.self),
            count: count))
      }
    }
    mutating func table(_ count: Int) -> Int {
      defer { offset += count * 388 }
      return offset
    }
    mutating func linear(_ rows: Int = 384, _ width: Int = 384) -> Dense {
      var weights = [Float]()
      weights.reserveCapacity(rows * width)
      for _ in 0..<rows {
        weights.append(contentsOf: row(at: offset, width: width))
        offset += width + 4
      }
      return Dense(weights: weights, bias: floats(rows))
    }
    mutating func norm() -> Norm { Norm(gain: floats(384), bias: floats(384)) }
  }

  private struct Norm {
    let gain, bias: [Float]
    func apply(_ input: inout [Float], residual: [Float]? = nil) {
      for base in stride(from: 0, to: input.count, by: 384) {
        var mean: Float = 0
        for j in base..<base + 384 {
          if let residual { input[j] += residual[j] }
          mean += input[j]
        }
        mean /= 384
        var sum: Float = 0
        for j in base..<base + 384 {
          input[j] -= mean
          sum += input[j] * input[j]
        }
        let scale = 1 / sqrt(sum / 384 + 1e-12)
        for j in 0..<384 { input[base + j] = input[base + j] * scale * gain[j] + bias[j] }
      }
    }
  }

  private struct Dense {
    let weights, bias: [Float]
    func project(_ input: [Float]) -> [Float] {
      let out = bias.count
      let width = weights.count / out
      let count = input.count / width
      var y = [Float](repeating: 0, count: count * out)
      cblas_sgemm(
        CblasRowMajor, CblasNoTrans, CblasTrans, Int32(count), Int32(out), Int32(width),
        1, input, Int32(width), weights, Int32(width), 0, &y, Int32(out))
      for i in 0..<count {
        for j in 0..<out { y[i * out + j] += bias[j] }
      }
      return y
    }
  }

  private struct Block {
    let query, key, value, output, rise, fall: Dense
    let context, post: Norm
    func apply(_ x: [Float]) -> [Float] {
      let n = x.count / 384
      let m = Int32(n)
      let q = query.project(x)
      let k = key.project(x)
      let v = value.project(x)
      var attention = [Float](repeating: 0, count: n * n)
      var values = [Float](repeating: 0, count: x.count)
      // Interleaved heads, no padded tokens. Each 32-channel head has its own softmax.
      q.withUnsafeBufferPointer { qs in
        k.withUnsafeBufferPointer { ks in
          v.withUnsafeBufferPointer { vs in
            values.withUnsafeMutableBufferPointer { dest in
              for h in stride(from: 0, to: 384, by: 32) {
                cblas_sgemm(
                  CblasRowMajor, CblasNoTrans, CblasTrans, m, m, 32, 1 / sqrtf(32),
                  qs.baseAddress! + h, 384, ks.baseAddress! + h, 384, 0, &attention, m)
                for base in stride(from: 0, to: n * n, by: n) {
                  var peak = -Float.infinity
                  for i in base..<base + n { peak = max(peak, attention[i]) }
                  var sum: Float = 0
                  for i in base..<base + n {
                    attention[i] = expf(attention[i] - peak)
                    sum += attention[i]
                  }
                  for i in base..<base + n { attention[i] /= sum }
                }
                cblas_sgemm(
                  CblasRowMajor, CblasNoTrans, CblasNoTrans, m, 32, m, 1,
                  attention, m, vs.baseAddress! + h, 384, 0, dest.baseAddress! + h, 384)
              }
            }
          }
        }
      }
      var z = output.project(values)
      context.apply(&z, residual: x)
      var f = rise.project(z)
      for i in f.indices { f[i] *= 0.5 * (1 + erff(f[i] * 0.70710678)) }
      var y = fall.project(f)
      post.apply(&y, residual: z)
      return y
    }
  }

  private let reader: Reader
  private let words: [String: Int]
  private let embeddings, positions: Int
  private let type: [Float]
  private let norm: Norm
  private let blocks: [Block]
  init?(directory: URL) {
    guard
      let data = try? Data(
        contentsOf: directory.appendingPathComponent("MiniLM.q8"), options: .mappedIfSafe),
      data.count == 22_864_632, data.prefix(8) == Data("AKSMINI1".utf8),
      let vocab = try? String(
        contentsOf: directory.appendingPathComponent("vocab.txt"), encoding: .utf8)
    else { return nil }
    let pieces = vocab.split(separator: "\n")
    guard pieces.count == 30522, pieces[101] == "[CLS]", pieces[102] == "[SEP]" else { return nil }
    words = Dictionary(
      pieces.enumerated().map { (String($1), $0) }, uniquingKeysWith: { a, _ in a })
    var r = Reader(data: data)
    norm = r.norm()
    let segment = r.table(2)
    type = r.row(at: segment)
    positions = r.table(512)
    embeddings = r.table(30522)
    var stack = [Block]()
    for _ in 0..<6 {
      stack.append(
        Block(
          query: r.linear(), key: r.linear(), value: r.linear(), output: r.linear(),
          rise: r.linear(1536, 384), fall: r.linear(384, 1536), context: r.norm(), post: r.norm()))
    }
    guard r.offset == data.count else { return nil }
    blocks = stack
    reader = r
  }

  private func tokens(_ text: String) -> [Int] {
    let s = String(text.prefix(450)).folding(
      options: .diacriticInsensitive, locale: Locale(identifier: "en_US_POSIX")
    ).lowercased()
    var ids = [101]
    var piece = ""
    func emit(_ word: String) {
      guard !word.isEmpty, ids.count < 63 else { return }
      if let id = words[word] {
        ids.append(id)
        return
      }
      let start = ids.count
      var rest = word[...]
      while !rest.isEmpty && ids.count < 63 {
        let prefix = ids.count == start ? "" : "##"
        var end = rest.endIndex
        while end > rest.startIndex, words[prefix + rest[..<end]] == nil {
          end = rest.index(before: end)
        }
        if end == rest.startIndex {
          ids.removeSubrange(start...)
          ids.append(100)
          return
        }
        ids.append(words[prefix + rest[..<end]] ?? 100)
        rest = rest[end...]
      }
    }
    for c in s {
      if c.isLetter || c.isNumber {
        piece.append(c)
      } else {
        emit(piece)
        piece = ""
        if !c.isWhitespace { emit(String(c)) }
      }
    }
    emit(piece)
    return ids + [102]
  }

  func encode(_ text: String) -> [Float] {
    let ids = tokens(text)
    var x = [Float]()
    x.reserveCapacity(ids.count * 384)
    for (i, id) in ids.enumerated() {
      let w = reader.row(at: embeddings + 388 * id)
      let p = reader.row(at: positions + 388 * i)
      for j in 0..<384 { x.append(w[j] + p[j] + type[j]) }
    }
    norm.apply(&x)
    for b in blocks { x = b.apply(x) }
    var result = [Float](repeating: 0, count: 384)
    for i in 0..<ids.count {
      for j in 0..<384 { result[j] += x[i * 384 + j] }
    }
    let length = max(1e-8, sqrt(result.reduce(Float(0)) { $0 + $1 * $1 }))
    return result.map { $0 / length }
  }
}
