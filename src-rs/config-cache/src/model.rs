//! The flattened preorder representation of a compiled configuration tree.

/// Owned nodes produced by the decoder.
pub(crate) enum Node {
    Null,
    Scalar(Vec<u8>),
    List(u32),
    Map(u32),
}

/// Borrowed nodes accepted by the encoder, without cloning scalar bytes.
pub(crate) enum NodeRef<'a> {
    Null,
    Scalar(&'a [u8]),
    List(u32),
    Map(u32),
}

impl<'a> From<&'a Node> for NodeRef<'a> {
    fn from(node: &'a Node) -> Self {
        match node {
            Node::Null => Self::Null,
            Node::Scalar(bytes) => Self::Scalar(bytes),
            Node::List(count) => Self::List(*count),
            Node::Map(count) => Self::Map(*count),
        }
    }
}
