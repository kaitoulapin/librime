use std::{
    fs::File,
    io::{Read, Write},
    path::Path,
};

#[allow(unsafe_code)]
#[cxx::bridge(namespace = "rime::cache")]
mod ffi {
    enum Kind {
        Null,
        Scalar,
        List,
        Map,
    }

    struct Node {
        kind: Kind,
        count: u32,
        bytes: Vec<u8>,
    }

    extern "Rust" {
        fn write_cache(path: &str, nodes: &[Node]) -> Result<()>;
        fn read_cache(path: &str) -> Result<Vec<Node>>;
    }
}

use ffi::{Kind, Node};

const MAGIC: &[u8; 8] = b"RIMEMP\x01\0";
const HEADER: usize = 20;
const MAX_BYTES: usize = 64 * 1024 * 1024;
const MAX_NODES: usize = 2_000_000;
const MAX_DEPTH: usize = 128;
type Result<T> = std::result::Result<T, Box<dyn std::error::Error>>;

fn check_depth(depth: usize) -> Result<()> {
    if depth > MAX_DEPTH {
        return Err("cache nesting limit exceeded".into());
    }
    Ok(())
}

// ConfigValue and map keys are byte strings, never coerced to numeric/bool types.
fn encode_node(
    nodes: &mut std::slice::Iter<'_, Node>,
    out: &mut Vec<u8>,
    depth: usize,
) -> Result<()> {
    check_depth(depth)?;
    let node = nodes.next().ok_or("incomplete node tree")?;
    match node.kind {
        Kind::Null => rmp::encode::write_nil(out)?,
        Kind::Scalar => rmp::encode::write_bin(out, &node.bytes)?,
        Kind::List => {
            rmp::encode::write_array_len(out, node.count)?;
            for _ in 0..node.count {
                encode_node(nodes, out, depth + 1)?;
            }
        }
        Kind::Map => {
            rmp::encode::write_map_len(out, node.count)?;
            for _ in 0..node.count {
                let key = nodes.next().ok_or("missing map key")?;
                if key.kind != Kind::Scalar {
                    return Err("invalid map key".into());
                }
                rmp::encode::write_bin(out, &key.bytes)?;
                encode_node(nodes, out, depth + 1)?;
            }
        }
        _ => return Err("unknown node kind".into()),
    }
    if out.len() > MAX_BYTES {
        return Err("cache byte limit exceeded".into());
    }
    Ok(())
}

struct Decoder<'a> {
    input: &'a [u8],
    nodes: Vec<Node>,
}

impl<'a> Decoder<'a> {
    fn take(&mut self, count: usize) -> Result<&'a [u8]> {
        let (head, tail) = self
            .input
            .split_at_checked(count)
            .ok_or("truncated cache")?;
        self.input = tail;
        Ok(head)
    }

    fn push(&mut self, kind: Kind, count: u32, bytes: Vec<u8>) -> Result<()> {
        if self.nodes.len() >= MAX_NODES {
            return Err("cache node limit exceeded".into());
        }
        self.nodes.push(Node { kind, count, bytes });
        Ok(())
    }

    fn marker(&mut self) -> Result<rmp::Marker> {
        Ok(rmp::decode::read_marker(&mut self.input).map_err(|_| "missing MessagePack marker")?)
    }

    fn length(&mut self, size: usize) -> Result<u32> {
        let bytes = self.take(size)?;
        Ok(match size {
            1 => u32::from(bytes[0]),
            2 => u32::from(u16::from_be_bytes(bytes.try_into()?)),
            4 => u32::from_be_bytes(bytes.try_into()?),
            _ => return Err("invalid length field".into()),
        })
    }

    fn scalar(&mut self, marker: rmp::Marker) -> Result<Vec<u8>> {
        use rmp::Marker::*;
        let len = match marker {
            Bin8 => self.length(1)?,
            Bin16 => self.length(2)?,
            Bin32 => self.length(4)?,
            _ => return Err("expected byte string".into()),
        };
        Ok(self.take(len as usize)?.to_vec())
    }

    fn node(&mut self, depth: usize) -> Result<()> {
        use rmp::Marker::*;
        check_depth(depth)?;
        let marker = self.marker()?;
        let (kind, count) = match marker {
            Null => return self.push(Kind::Null, 0, Vec::new()),
            Bin8 | Bin16 | Bin32 => {
                let bytes = self.scalar(marker)?;
                return self.push(Kind::Scalar, 0, bytes);
            }
            FixArray(n) => (Kind::List, u32::from(n)),
            Array16 => (Kind::List, self.length(2)?),
            Array32 => (Kind::List, self.length(4)?),
            FixMap(n) => (Kind::Map, u32::from(n)),
            Map16 => (Kind::Map, self.length(2)?),
            Map32 => (Kind::Map, self.length(4)?),
            _ => return Err("unsupported MessagePack type".into()),
        };
        let minimum = if kind == Kind::Map { 2 } else { 1 };
        if count as usize > self.input.len() / minimum
            || count as usize > (MAX_NODES - self.nodes.len()) / minimum
        {
            return Err("invalid collection length".into());
        }
        self.push(kind, count, Vec::new())?;
        for _ in 0..count {
            if kind == Kind::Map {
                let marker = self.marker()?;
                let key = self.scalar(marker)?;
                self.push(Kind::Scalar, 0, key)?;
            }
            self.node(depth + 1)?;
        }
        Ok(())
    }
}

fn encode(nodes: &[Node]) -> Result<Vec<u8>> {
    if nodes.len() > MAX_NODES {
        return Err("cache node limit exceeded".into());
    }
    let mut payload = Vec::new();
    let mut iter = nodes.iter();
    encode_node(&mut iter, &mut payload, 0)?;
    if iter.next().is_some() {
        return Err("trailing nodes".into());
    }
    let mut result = Vec::with_capacity(HEADER + payload.len());
    result.extend_from_slice(MAGIC);
    result.extend_from_slice(&(payload.len() as u64).to_le_bytes());
    result.extend_from_slice(&crc32fast::hash(&payload).to_le_bytes());
    result.extend_from_slice(&payload);
    Ok(result)
}

fn decode(bytes: &[u8]) -> Result<Vec<Node>> {
    if bytes.len() < HEADER || &bytes[..8] != MAGIC {
        return Err("invalid cache version or header".into());
    }
    let payload = &bytes[HEADER..];
    if payload.len() > MAX_BYTES
        || u64::from_le_bytes(bytes[8..16].try_into()?) != payload.len() as u64
        || u32::from_le_bytes(bytes[16..20].try_into()?) != crc32fast::hash(payload)
    {
        return Err("invalid cache length or checksum".into());
    }
    let mut decoder = Decoder {
        input: payload,
        nodes: Vec::new(),
    };
    decoder.node(0)?;
    if !decoder.input.is_empty() {
        return Err("trailing MessagePack data".into());
    }
    Ok(decoder.nodes)
}

fn write_cache(path: &str, nodes: &[Node]) -> Result<()> {
    let bytes = encode(nodes)?;
    let target = Path::new(path);
    let parent = target.parent().ok_or("missing cache directory")?;
    let mut temporary = tempfile::NamedTempFile::new_in(parent)?;
    temporary.write_all(&bytes)?;
    temporary.as_file().sync_all()?;
    temporary.persist(target)?;
    Ok(())
}

fn read_cache(path: &str) -> Result<Vec<Node>> {
    let file = File::open(path)?;
    let mut reader = file.take((HEADER + MAX_BYTES + 1) as u64);
    let mut bytes = Vec::new();
    reader.read_to_end(&mut bytes)?;
    decode(&bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    fn scalar(bytes: &[u8]) -> Node {
        Node {
            kind: Kind::Scalar,
            count: 0,
            bytes: bytes.to_vec(),
        }
    }

    #[test]
    fn preserves_byte_strings_and_structure() {
        let tree = vec![
            Node {
                kind: Kind::Map,
                count: 1,
                bytes: vec![],
            },
            scalar(b"map/key"),
            Node {
                kind: Kind::List,
                count: 3,
                bytes: vec![],
            },
            scalar(b"001"),
            scalar(&[0xff, 0, b'x']),
            Node {
                kind: Kind::Null,
                count: 0,
                bytes: vec![],
            },
        ];
        let bytes = encode(&tree).unwrap();
        let decoded = decode(&bytes).unwrap();
        assert_eq!(encode(&decoded).unwrap(), bytes);
        assert_eq!(decoded[4].bytes, [0xff, 0, b'x']);
        for end in 0..bytes.len() {
            assert!(decode(&bytes[..end]).is_err());
        }
        let mut corrupt = bytes;
        *corrupt.last_mut().unwrap() ^= 1;
        assert!(decode(&corrupt).is_err());
    }

    #[test]
    fn rejects_invalid_tree() {
        assert!(encode(&[]).is_err());
        assert!(encode(&[scalar(b"a"), scalar(b"b")]).is_err());
    }

    #[test]
    fn rejects_malformed_payloads_even_with_valid_crc() {
        fn envelope(payload: &[u8]) -> Vec<u8> {
            let mut bytes = MAGIC.to_vec();
            bytes.extend_from_slice(&(payload.len() as u64).to_le_bytes());
            bytes.extend_from_slice(&crc32fast::hash(payload).to_le_bytes());
            bytes.extend_from_slice(payload);
            bytes
        }
        for malformed in [
            vec![0xc0, 0xc0],                   // trailing node
            vec![0xc3],                         // unsupported boolean
            vec![0xc6, 0xff, 0xff, 0xff, 0xff], // impossible binary length
            vec![0xdd, 0xff, 0xff, 0xff, 0xff], // impossible array length
            vec![0x81, 0xc0, 0xc0],             // null map key
        ] {
            assert!(decode(&envelope(&malformed)).is_err());
        }
        let mut too_deep = vec![0x91; MAX_DEPTH + 1];
        too_deep.push(0xc0);
        assert!(decode(&envelope(&too_deep)).is_err());
    }

    #[test]
    fn invalid_write_leaves_existing_cache_intact() {
        let directory = tempfile::tempdir().unwrap();
        let target = directory.path().join("config.config.bin");
        let name = target.to_str().unwrap();
        write_cache(name, &[scalar(b"first")]).unwrap();
        let original = std::fs::read(&target).unwrap();
        assert!(write_cache(name, &[]).is_err());
        assert_eq!(std::fs::read(&target).unwrap(), original);
        write_cache(name, &[scalar(b"second")]).unwrap();
        assert_eq!(read_cache(name).unwrap()[0].bytes, b"second");
        assert_eq!(std::fs::read_dir(directory.path()).unwrap().count(), 1);
    }
}
