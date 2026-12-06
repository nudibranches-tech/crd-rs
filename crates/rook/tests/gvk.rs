//! Pin the group/version/kind each generated type is bound to.

use kube::Resource;

fn gvk<K: Resource<DynamicType = ()>>() -> (String, String, String) {
    (
        K::group(&()).to_string(),
        K::version(&()).to_string(),
        K::kind(&()).to_string(),
    )
}

#[test]
fn kinds_bind_to_ceph_rook_io_v1() {
    let expect = |k: &str| ("ceph.rook.io".to_string(), "v1".to_string(), k.to_string());
    assert_eq!(
        gvk::<crd_rs_rook::ceph_cluster::CephCluster>(),
        expect("CephCluster")
    );
    assert_eq!(
        gvk::<crd_rs_rook::ceph_block_pool::CephBlockPool>(),
        expect("CephBlockPool")
    );
    assert_eq!(
        gvk::<crd_rs_rook::ceph_filesystem::CephFilesystem>(),
        expect("CephFilesystem")
    );
    assert_eq!(
        gvk::<crd_rs_rook::ceph_object_store::CephObjectStore>(),
        expect("CephObjectStore")
    );
    assert_eq!(
        gvk::<crd_rs_rook::ceph_object_store_user::CephObjectStoreUser>(),
        expect("CephObjectStoreUser")
    );
}
