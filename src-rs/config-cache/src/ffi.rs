//! CXX boundary. Accept the wire representation by reference and move decoded
//! scalar buffers into the returned C++-visible vector.

use crate::{
    Result,
    model::{Node, NodeRef},
    storage,
};
use std::path::Path;

#[allow(unsafe_code)]
#[cxx::bridge(namespace = "rime::cache")]
mod bridge {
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

impl<'a> TryFrom<&'a bridge::Node> for NodeRef<'a> {
    type Error = Box<dyn std::error::Error>;

    fn try_from(node: &'a bridge::Node) -> Result<Self> {
        Ok(match node.kind {
            bridge::Kind::Null => Self::Null,
            bridge::Kind::Scalar => Self::Scalar(&node.bytes),
            bridge::Kind::List => Self::List(node.count),
            bridge::Kind::Map => Self::Map(node.count),
            _ => return Err("unknown node kind".into()),
        })
    }
}

impl From<Node> for bridge::Node {
    fn from(node: Node) -> Self {
        let (kind, count, bytes) = match node {
            Node::Null => (bridge::Kind::Null, 0, Vec::new()),
            Node::Scalar(bytes) => (bridge::Kind::Scalar, 0, bytes),
            Node::List(count) => (bridge::Kind::List, count, Vec::new()),
            Node::Map(count) => (bridge::Kind::Map, count, Vec::new()),
        };
        Self { kind, count, bytes }
    }
}

fn write_cache(path: &str, nodes: &[bridge::Node]) -> Result<()> {
    storage::write_cache(Path::new(path), nodes.iter().map(NodeRef::try_from))
}

fn read_cache(path: &str) -> Result<Vec<bridge::Node>> {
    storage::read_cache(Path::new(path))
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn bridge_rejects_unknown_discriminant_without_overwriting_cache() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("invalid.config.bin");
        let path = path.to_str().unwrap();
        let valid = bridge::Node {
            kind: bridge::Kind::Scalar,
            count: 0,
            bytes: b"valid".to_vec(),
        };
        write_cache(path, &[valid]).unwrap();
        let original = std::fs::read(path).unwrap();
        let invalid = bridge::Node {
            kind: bridge::Kind { repr: u8::MAX },
            count: 0,
            bytes: Vec::new(),
        };
        assert!(write_cache(path, &[invalid]).is_err());
        assert_eq!(std::fs::read(path).unwrap(), original);
    }

    #[test]
    fn bridge_preserves_wire_nodes_and_raw_bytes() {
        let directory = tempfile::tempdir().unwrap();
        let path = directory.path().join("bridge.config.bin");
        let path = path.to_str().unwrap();
        let nodes = [
            bridge::Node {
                kind: bridge::Kind::Map,
                count: 1,
                bytes: vec![],
            },
            bridge::Node {
                kind: bridge::Kind::Scalar,
                count: 0,
                bytes: b"key".to_vec(),
            },
            bridge::Node {
                kind: bridge::Kind::Scalar,
                count: 0,
                bytes: vec![0xff, 0],
            },
        ];
        write_cache(path, &nodes).unwrap();
        let decoded = read_cache(path).unwrap();
        assert_eq!(decoded.len(), nodes.len());
        for (actual, expected) in decoded.iter().zip(&nodes) {
            assert!(actual.kind == expected.kind);
            assert_eq!(actual.count, expected.count);
            assert_eq!(actual.bytes, expected.bytes);
        }
    }
}
