//! Bounded file reads and atomic cache replacement.

use crate::{
    Result,
    codec::{HEADER, MAX_BYTES, decode, encode},
    model::{Node, NodeRef},
};
use std::{
    fs::File,
    io::{Read, Write},
    path::Path,
};

pub(crate) fn write_cache<'a>(
    target: &Path,
    nodes: impl ExactSizeIterator<Item = Result<NodeRef<'a>>>,
) -> Result<()> {
    let bytes = encode(nodes)?;
    let parent = target.parent().ok_or("missing cache directory")?;
    let mut temporary = tempfile::NamedTempFile::new_in(parent)?;
    temporary.write_all(&bytes)?;
    temporary.as_file().sync_all()?;
    temporary.persist(target)?;
    Ok(())
}

pub(crate) fn read_cache<T: From<Node>>(path: &Path) -> Result<Vec<T>> {
    let file = File::open(path)?;
    let mut reader = file.take((HEADER + MAX_BYTES + 1) as u64);
    let mut bytes = Vec::new();
    reader.read_to_end(&mut bytes)?;
    decode(&bytes)
}

#[cfg(test)]
mod tests {
    use super::*;

    #[test]
    fn invalid_write_leaves_existing_cache_intact() {
        let directory = tempfile::tempdir().unwrap();
        let target = directory.path().join("config.config.bin");
        write_cache(&target, std::iter::once(Ok(NodeRef::Scalar(b"first")))).unwrap();
        let original = std::fs::read(&target).unwrap();
        assert!(write_cache(&target, std::iter::empty()).is_err());
        assert_eq!(std::fs::read(&target).unwrap(), original);
        write_cache(&target, std::iter::once(Ok(NodeRef::Scalar(b"second")))).unwrap();
        assert!(
            matches!(&read_cache::<Node>(&target).unwrap()[0], Node::Scalar(bytes) if bytes == b"second")
        );
        assert_eq!(std::fs::read_dir(directory.path()).unwrap().count(), 1);
    }
}
