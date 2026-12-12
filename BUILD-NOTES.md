# Build notes

- v0.3.6: container discovery now walks the data volume with fsgetpath and reads the
  container identity xattr, the same way GestaltX does; the target file is granted
  directly before a write so directory tokens do not block saving the plist.
