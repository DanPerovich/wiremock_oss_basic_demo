# Customer WireMock OSS Requirements

## Overview

Create WireMock OSS/standalone stubs for both **JSON/REST** and **SOAP** services.

## Stub Behaviour

Stubs should return responses **dynamically** based on:

- Request content
- Specific input values
- Request body elements
- URL/querypath parameters

## HTTP Method Support

Stubs should support different HTTP methods depending on the service contract:

- `GET`
- `POST`
- `PUT`

## Response Construction

The response behaviour should be driven by the incoming request data, so that relevant items from the request can be used to determine or construct the response.

## Proxy Configuration

Evaluate whether WireMock OSS/standalone can be used to record a live API and whether it can proxy requests from the mock API to the live service

## Not supported by WireMock OSS

Configure the mockAPI to use **external data sources** such as **CSV** or **Excel** files to read test data and generate responses accordingly.  Reproduce statefulnes of recorded APIs.