//! Pin the group/version/kind each generated type is bound to, so a regeneration
//! that moves a kind to another API version is noticed.

use kube::Resource;

fn gvk<K: Resource<DynamicType = ()>>() -> (String, String, String) {
    (
        K::group(&()).to_string(),
        K::version(&()).to_string(),
        K::kind(&()).to_string(),
    )
}

#[test]
fn kinds_bind_to_the_deployed_api_versions() {
    let expect = |g: &str, v: &str, k: &str| (g.to_string(), v.to_string(), k.to_string());
    assert_eq!(
        gvk::<crd_rs_kserve::inference_service::InferenceService>(),
        expect("serving.kserve.io", "v1beta1", "InferenceService")
    );
    assert_eq!(
        gvk::<crd_rs_kserve::llm_inference_service::LlmInferenceService>(),
        expect("serving.kserve.io", "v1alpha2", "LLMInferenceService")
    );
    assert_eq!(
        gvk::<crd_rs_kserve::llm_inference_service_v1alpha1::LlmInferenceService>(),
        expect("serving.kserve.io", "v1alpha1", "LLMInferenceService")
    );
}
