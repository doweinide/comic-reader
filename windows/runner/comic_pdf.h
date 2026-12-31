#ifndef RUNNER_COMIC_PDF_H_
#define RUNNER_COMIC_PDF_H_

#include <flutter/encodable_value.h>
#include <flutter/method_call.h>
#include <flutter/method_result.h>

#include <memory>

void HandleComicPdf(
    const flutter::MethodCall<flutter::EncodableValue>& call,
    std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result,
    std::weak_ptr<void> lifetime);

#endif
